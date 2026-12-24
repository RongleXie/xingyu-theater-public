import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _remoteSpeeds = [0.75, 1.0, 1.25, 1.5, 2.0];

/// One phone per explicitly started trusted-LAN listener. HTTP is unencrypted.
class RemoteServer {
  RemoteServer({
    required this.snapshot,
    required this.command,
    required this.html,
    this.posters,
    this.pairLifetime = const Duration(minutes: 2),
    this.sessionLifetime = const Duration(hours: 2),
  });

  final Map<String, dynamic> Function() snapshot;
  final Future<void> Function(String action, String? episode, int generation)
  command;
  final String html;
  final Future<Map<String, String>> Function()? posters;
  final Duration pairLifetime;
  final Duration sessionLifetime;
  final _random = Random.secure();
  final _clock = Stopwatch();
  HttpServer? _listener;
  Timer? _monitor;
  String _origin = '';
  String _pin = '';
  String? _session;
  String? _phone;
  int _epoch = 0;
  Duration _deadline = Duration.zero;
  int _second = -1;
  int _requests = 0;
  int _commands = 0;
  int _active = 0;
  bool _busy = false;
  int _operation = 0;
  Duration? _busySince;

  bool get paired => _session != null && _clock.elapsed < _deadline;
  bool get acceptingPair => _pin.isNotEmpty && _clock.elapsed < pairLifetime;
  String get pairingUrl => acceptingPair ? '$_origin/#$_pin' : '';

  static bool isLocal(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4) return false;
    final b = address.rawAddress;
    return address.isLoopback ||
        b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168);
  }

  String _secret() =>
      base64UrlEncode(List.generate(24, (_) => _random.nextInt(256)));

  Future<void> start(InternetAddress address, {int port = 0}) async {
    if (!isLocal(address)) throw ArgumentError('请指定本地 IPv4 地址');
    if (_listener != null) throw StateError('请先关闭当前遥控');
    final epoch = ++_epoch;
    final server = await HttpServer.bind(address, port, backlog: 8);
    if (epoch != _epoch) {
      await server.close(force: true);
      return;
    }
    _listener = server;
    server.idleTimeout = const Duration(seconds: 5);
    _origin = Uri(
      scheme: 'http',
      host: address.address,
      port: server.port,
    ).origin;
    _pin = _secret();
    _second = -1;
    _clock
      ..reset()
      ..start();
    server.listen(
      (request) => unawaited(_serve(request, epoch)),
      onError: (Object _) {
        if (epoch == _epoch) unawaited(stop());
      },
    );
    if (!address.isLoopback) {
      _monitor = Timer.periodic(const Duration(seconds: 5), (_) async {
        try {
          final interfaces = await NetworkInterface.list(
            type: InternetAddressType.IPv4,
          );
          final present = interfaces
              .expand((i) => i.addresses)
              .contains(address);
          if (!present && epoch == _epoch) await stop();
        } on SocketException {
          if (epoch == _epoch) await stop();
        }
      });
    }
  }

  void _revoke() {
    _pin = '';
    _session = null;
    _phone = null;
  }

  Future<void> stop() async {
    ++_epoch;
    _monitor?.cancel();
    _monitor = null;
    _clock.stop();
    _revoke();
    final server = _listener;
    _listener = null;
    await server?.close(force: true);
  }

  Future<void> _serve(HttpRequest request, int epoch) async {
    final response = request.response;
    _active++;
    try {
      response.deadline = request.uri.path == '/v1/command'
          ? const Duration(seconds: 55)
          : const Duration(seconds: 12);
      response.headers
        ..set('Cache-Control', 'no-store')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
        );
      try {
        final data = await _route(request, epoch);
        if (data == null) {
          response.headers.contentType = ContentType.html;
          response.write(html);
        } else {
          _json(response, 200, data);
        }
      } on _Problem catch (problem) {
        _json(response, problem.status, {'error': problem.message});
      } on FormatException {
        _json(response, 400, {'error': '消息格式有误'});
      } on TimeoutException {
        _json(response, 408, {'error': '接收超时'});
      } catch (_) {
        _json(response, 500, {'error': '电视暂时无法处理，请重试'});
      }
      await response.close();
    } on IOException {
      // A disconnected phone no longer needs a response.
    } on StateError {
      // The listener or response has already closed.
    } finally {
      _active--;
    }
  }

  void _json(HttpResponse response, int status, Map<String, dynamic> data) {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(data));
  }

  Future<Map<String, dynamic>?> _route(HttpRequest request, int epoch) async {
    final peer = request.connectionInfo?.remoteAddress;
    final headers = request.headers;
    final path = request.uri.path;
    final host = headers.value('host');
    if (epoch != _epoch ||
        peer == null ||
        !isLocal(peer) ||
        'http://$host' != _origin ||
        request.uri.hasQuery) {
      throw const _Problem(403, '仅限当前局域网');
    }
    final second = _clock.elapsed.inSeconds;
    if (_second != second) {
      _second = second;
      _requests = _commands = 0;
    }
    if (_active > 8 || ++_requests > 24) throw const _Problem(429, '请稍后再试');
    if (request.method == 'GET' && path == '/') return null;
    if (request.method != 'POST' ||
        !const {
          '/v1/pair',
          '/v1/state',
          '/v1/posters',
          '/v1/command',
          '/v1/revoke',
        }.contains(path)) {
      throw const _Problem(404, '没有此操作');
    }
    if (headers.value('origin') != _origin) throw const _Problem(403, '来源不符');
    if (headers.contentType?.mimeType != 'application/json') {
      throw const _Problem(415, '仅接受 JSON');
    }
    if (request.contentLength < 0) throw const _Problem(411, '请提供消息长度');
    if (request.contentLength > 1024) throw const _Problem(413, '消息过长');
    final raw = await utf8.decoder
        .bind(request)
        .join()
        .timeout(const Duration(seconds: 3));
    if (epoch != _epoch) throw const _Problem(401, '会话已关闭');
    final body = jsonDecode(raw);
    if (body is! Map<String, dynamic>) throw const _Problem(400, '消息格式有误');
    if (path == '/v1/pair') {
      if (!acceptingPair || body.length != 1 || body['pin'] != _pin) {
        throw const _Problem(401, '请在电视上重新开启遥控并扫码');
      }
      _pin = '';
      _session = _secret();
      _phone = peer.address;
      _deadline = _clock.elapsed + sessionLifetime;
      return {'session': _session};
    }
    if (!paired ||
        peer.address != _phone ||
        headers.value('authorization') != 'Bearer $_session') {
      throw const _Problem(401, '请在电视上重新开启遥控并扫码');
    }
    if (path == '/v1/revoke') {
      _revoke();
      return {'revoked': true};
    }
    if (path == '/v1/state') return snapshot();
    if (path == '/v1/posters') {
      final images = await posters?.call();
      if (epoch != _epoch || !paired) throw const _Problem(401, '会话已关闭');
      return {'images': images ?? <String, String>{}};
    }
    if (++_commands > 6) throw const _Problem(429, '操作太快，请稍后再试');
    if (_busy &&
        _busySince != null &&
        _clock.elapsed - _busySince! > const Duration(seconds: 45)) {
      _busy = false;
      _busySince = null;
      _operation++;
    }
    if (_busy) throw const _Problem(409, '正在切换，请稍后再试');
    final action = body['action'];
    final generation = body['generation'];
    final episode = body['episode'];
    if (generation is! int ||
        action is! String ||
        !const {
          'select',
          'play',
          'retry',
          'pause',
          'next',
          'cancelSpeed',
          'seek',
          'speed',
        }.contains(action) ||
        (action == 'select'
            ? episode is! String || body.length != 3
            : (action == 'seek' || action == 'speed')
            ? episode is! String || body.length != 3
            : body.length != 2)) {
      throw const _Problem(400, '操作无效');
    }
    final state = snapshot();
    if (generation != state['generation']) {
      throw const _Problem(409, '剧集已切换，请重试');
    }
    if (action == 'select') {
      final valid = (state['items'] as List).any(
        (show) =>
            (show['episodes'] as List).any((item) => item['id'] == episode),
      );
      if (!valid) throw const _Problem(400, '没有此剧集');
    } else if ((action == 'seek' || action == 'speed') &&
        state['episode'] == null) {
      throw const _Problem(409, '请先选择剧集');
    } else if (action == 'seek') {
      final seconds = int.tryParse(episode as String? ?? '');
      if (seconds == null || seconds < 0 || seconds > 24 * 60 * 60) {
        throw const _Problem(400, '进度无效');
      }
    } else if (action == 'speed') {
      final speed = double.tryParse(episode as String? ?? '');
      if (speed == null || !_remoteSpeeds.contains(speed)) {
        throw const _Problem(400, '倍速无效');
      }
    } else if (state['episode'] == null) {
      throw const _Problem(409, '请先选择剧集');
    }
    final operation = ++_operation;
    _busy = true;
    _busySince = _clock.elapsed;
    try {
      await command(action, episode as String?, generation);
      if (epoch != _epoch || !paired) throw const _Problem(401, '会话已关闭');
      return snapshot();
    } finally {
      if (_operation == operation) {
        _busy = false;
        _busySince = null;
      }
    }
  }
}

class _Problem implements Exception {
  const _Problem(this.status, this.message);
  final int status;
  final String message;
}
