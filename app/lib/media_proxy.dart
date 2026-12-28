import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'proxy_settings.dart';

enum MediaReadFailure { interrupted, timeout }

/// A loopback URL and its registered upstream request.
class MediaProxyRoute {
  MediaProxyRoute._(this.uri, this._release);

  final Uri uri;
  final Future<void> Function() _release;
  bool _closed = false;
  MediaReadFailure? _readFailure;
  MediaReadFailure? get readFailure => _readFailure;
  void Function(MediaReadFailure?)? _onReadChange;

  void _setFailure(MediaReadFailure? value) {
    if (_closed || _readFailure == value) return;
    _readFailure = value;
    _onReadChange?.call(value);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _readFailure = null;
    _onReadChange = null;
    await _release();
  }
}

/// Relays native-player HTTP requests through the active profile's proxy.
class MediaProxyServer {
  MediaProxyServer(
    this._settings, {
    this.readTimeout = const Duration(seconds: 20),
    bool? runInIsolate,
  }) : _runInIsolate = runInIsolate ?? Platform.isWindows;

  static const _connectTimeout = Duration(seconds: 20);
  static const _responseHeaders = [
    HttpHeaders.acceptRangesHeader,
    HttpHeaders.cacheControlHeader,
    HttpHeaders.contentLengthHeader,
    HttpHeaders.contentRangeHeader,
    HttpHeaders.contentTypeHeader,
    HttpHeaders.etagHeader,
    HttpHeaders.expiresHeader,
    HttpHeaders.lastModifiedHeader,
    HttpHeaders.locationHeader,
  ];
  static const _forwardRequestHeaders = [
    HttpHeaders.acceptHeader,
    HttpHeaders.ifModifiedSinceHeader,
    HttpHeaders.ifNoneMatchHeader,
    HttpHeaders.ifRangeHeader,
    HttpHeaders.rangeHeader,
  ];
  static const _blockedRequestHeaders = {
    'connection',
    'content-length',
    'host',
    'proxy-authorization',
    'proxy-connection',
    'range',
    'transfer-encoding',
  };

  final ProxySettings _settings;
  final Duration readTimeout;
  final bool _runInIsolate;
  _RelayWorker? _worker;
  final _random = Random.secure();
  final _routes = <String, _MediaSource>{};
  HttpServer? _server;
  Future<HttpServer>? _serverStarting;
  bool _disposed = false;

  Future<MediaProxyRoute> open(Uri url, Map<String, String> headers) async {
    if (_disposed) throw StateError('媒体代理已关闭');
    if (!_settings.valid) throw const FormatException('代理配置无效');
    if (url.scheme != 'http' && url.scheme != 'https') {
      throw const FormatException('媒体代理只接受 HTTP(S) 地址');
    }

    if (_runInIsolate) {
      if (_worker?.stopped == true) _worker = null;
      final worker = _worker ??= _RelayWorker(_settings, readTimeout);
      final route = await worker.open(url, Map.unmodifiable(headers));
      if (_disposed) throw StateError('媒体代理已关闭');
      return route;
    }

    final server = await _ensureServer();
    if (_disposed) throw StateError('媒体代理已关闭');
    // Media Foundation uses the suffix to select the MP4 handler.
    final name = '${_newToken()}.mp4';
    final route = MediaProxyRoute._(
      Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/$name'),
      () async => _retire(name),
    );
    _routes[name] = _MediaSource(url, Map.unmodifiable(headers), route);
    return route;
  }

  void _retire(String name) => _routes.remove(name)?.close();

  Future<HttpServer> _ensureServer() async {
    if (_disposed) throw StateError('媒体代理已关闭');
    final current = _server;
    if (current != null) return current;
    final pending = _serverStarting;
    if (pending != null) return pending;

    final starting = _startServer();
    _serverStarting = starting;
    try {
      return await starting;
    } finally {
      if (identical(_serverStarting, starting)) _serverStarting = null;
    }
  }

  Future<HttpServer> _startServer() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_disposed) {
      await server.close(force: true);
      throw StateError('媒体代理已关闭');
    }
    _server = server;
    server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) {},
    );
    return server;
  }

  String _newToken() => base64Url
      .encode(List<int>.generate(24, (_) => _random.nextInt(256)))
      .replaceAll('=', '');

  Future<void> _handle(HttpRequest request) async {
    if (request.method != 'GET' && request.method != 'HEAD') {
      await _respond(request.response, HttpStatus.methodNotAllowed);
      return;
    }
    final segments = request.uri.pathSegments;
    final source = segments.length == 1 ? _routes[segments.single] : null;
    if (source == null) {
      await _respond(request.response, HttpStatus.notFound);
      return;
    }

    final client = HttpClient()..autoUncompress = false;
    final response = request.response;
    source.active[response] = client;
    // A seek may supersede a pending GET without closing its socket. Never
    // let that older read or a metadata-only HEAD affect the newest one.
    if (request.method == 'GET') {
      source.latestRead = response;
      source.route._setFailure(null);
    }
    void upstreamFailed(Object error) {
      if (!identical(source.latestRead, response)) return;
      if (error is TimeoutException) {
        source.route._setFailure(MediaReadFailure.timeout);
      } else if (error is IOException) {
        source.route._setFailure(MediaReadFailure.interrupted);
      }
    }

    response.done.ignore();
    var responseStarted = false;
    var awaitingHeaders = true;
    try {
      applyProxy(client, _settings);
      final upstreamRequest = await client
          .openUrl(request.method, source.url)
          .timeout(_connectTimeout);
      if (!source.active.containsKey(response)) return;
      upstreamRequest.maxRedirects = 5;
      for (final entry in source.headers.entries) {
        if (!_blockedRequestHeaders.contains(entry.key.toLowerCase())) {
          upstreamRequest.headers.set(entry.key, entry.value);
        }
      }
      for (final name in _forwardRequestHeaders) {
        final value = request.headers.value(name);
        if (value != null) upstreamRequest.headers.set(name, value);
      }
      upstreamRequest.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');

      final upstream = await upstreamRequest.close().timeout(_connectTimeout);
      awaitingHeaders = false;
      if (!source.active.containsKey(response)) return;
      response.statusCode = upstream.statusCode;
      for (final name in _responseHeaders) {
        for (final value in upstream.headers[name] ?? const <String>[]) {
          response.headers.add(name, value);
        }
      }
      // Only time out stalled reads. A long video or a paused downstream
      // consumer must not hit a deadline for the entire stream.
      // Observe only upstream errors. Writing to a native player which has
      // abandoned its request during a seek can itself throw an IOException.
      final body = upstream.timeout(readTimeout).handleError((Object error) {
        upstreamFailed(error);
        throw error;
      });
      if (request.method == 'HEAD') {
        await body.drain<void>();
        responseStarted = true;
      } else {
        responseStarted = true;
        response.bufferOutput = false;
        await response.addStream(body);
      }
      await response.close();
    } catch (error) {
      if (!source.active.containsKey(response)) return;
      if (awaitingHeaders) upstreamFailed(error);
      if (responseStarted) {
        // A partial MP4 cannot be followed by a second HTTP response.
        response.deadline = Duration.zero;
      } else {
        await _respond(response, HttpStatus.badGateway);
      }
    } finally {
      if (identical(source.latestRead, response)) source.latestRead = null;
      source.active.remove(response);
      client.close(force: true);
    }
  }

  Future<void> _respond(HttpResponse response, int statusCode) async {
    try {
      response.statusCode = statusCode;
      if (statusCode == HttpStatus.badGateway) {
        final body = utf8.encode('媒体请求失败');
        // Clearing the source headers also disables chunked encoding.
        // Frame the error explicitly so keep-alive readers can finish.
        response.headers.clear();
        response.headers.contentType = ContentType.text;
        response.contentLength = body.length;
        response.add(body);
      }
      await response.close();
    } on IOException {
      // The native player can drop a pending request during a seek.
    }
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    final worker = _worker;
    if (worker != null) return worker.close();
    for (final source in _routes.values) {
      source.close();
    }
    _routes.clear();
    final server = _server;
    _server = null;
    if (server != null) await server.close(force: true);
    final starting = _serverStarting;
    if (starting != null) {
      try {
        await starting;
      } on StateError {
        // Startup closes its socket if disposal wins the race.
      }
    }
  }
}

// On Windows a synchronous native seek or shutdown can block Flutter's event
// loop while waiting for a loopback read. Diagnostics send only a temporary
// route ID and a closed error category, never an upstream exception.
class _RelayWorker {
  _RelayWorker(ProxySettings settings, Duration readTimeout) {
    _events.listen((event) {
      if (event is SendPort) {
        _commands = event;
        if (_closing) event.send(null);
        _ready.complete();
      } else if (event case (int id, Uri? uri)) {
        _pending.remove(id)?.complete(uri);
      } else if (event case (
        route: int id,
        failure: MediaReadFailure? failure,
      )) {
        _routes[id]?._setFailure(failure);
      } else {
        // Exit and uncaught error notifications both retire this worker.
        // Do not forward exceptions that may contain private URLs.
        _finish();
      }
    });
    Isolate.spawn(
      _serve,
      (_events.sendPort, settings, readTimeout),
      onExit: _events.sendPort,
      onError: _events.sendPort,
    ).then((isolate) {
      if (stopped) {
        isolate.kill(priority: Isolate.immediate);
      } else {
        _isolate = isolate;
      }
    }, onError: (Object _) => _finish());
  }

  static const _limit = Duration(seconds: 5);
  final _events = ReceivePort();
  final _ready = Completer<void>();
  final _exited = Completer<void>();
  final _pending = <int, Completer<Uri?>>{};
  final _routes = <int, MediaProxyRoute>{};
  Isolate? _isolate;
  SendPort? _commands;
  int _nextId = 0;
  bool _closing = false;
  bool get stopped => _exited.isCompleted;

  void _finish() {
    if (stopped) return;
    _events.close();
    if (!_ready.isCompleted) _ready.complete();
    for (final reply in _pending.values) {
      reply.complete(null);
    }
    _pending.clear();
    _routes.clear();
    _exited.complete();
  }

  void _abort() {
    _isolate?.kill(priority: Isolate.immediate);
    _finish();
  }

  Future<Uri?> _send(SendPort port, int id, Object request) {
    final reply = _pending[id] = Completer<Uri?>();
    port.send((id, request));
    return reply.future.timeout(
      _limit,
      onTimeout: () {
        _abort();
        return null;
      },
    );
  }

  Future<MediaProxyRoute> open(Uri url, Map<String, String> headers) async {
    await _ready.future.timeout(_limit, onTimeout: _abort);
    final port = _commands;
    if (port == null || stopped || _closing) throw StateError('媒体代理已关闭');
    final id = ++_nextId;
    final uri = await _send(port, id, (url, headers));
    if (uri == null || stopped || _closing) throw StateError('媒体代理已关闭');
    return _routes[id] = MediaProxyRoute._(uri, () async {
      _routes.remove(id);
      // Send cancellation before the parent can enter native shutdown.
      if (!stopped && !_closing) {
        await _send(port, ++_nextId, uri.pathSegments.single);
      }
    });
  }

  Future<void> close() async {
    _closing = true;
    // Send before entering a synchronous native teardown. If startup is still
    // pending, the ready handler sends the same command when the port arrives.
    _commands?.send(null);
    await _exited.future.timeout(_limit, onTimeout: _abort);
  }

  static Future<void> _serve((SendPort, ProxySettings, Duration) args) async {
    final (owner, settings, timeout) = args;
    final relay = MediaProxyServer(
      settings,
      readTimeout: timeout,
      runInIsolate: false,
    );
    await relay._ensureServer();
    final commands = ReceivePort();
    owner.send(commands.sendPort);
    await for (final command in commands) {
      switch (command) {
        case (int id, (Uri url, Map<String, String> headers)):
          final route = await relay.open(url, headers);
          route._onReadChange = (failure) =>
              owner.send((route: id, failure: failure));
          owner.send((id, route.uri));
        case (int id, String name):
          relay._retire(name);
          owner.send((id, null));
        case null:
          commands.close();
          await relay.close();
          Isolate.exit();
      }
    }
  }
}

class _MediaSource {
  _MediaSource(this.url, this.headers, this.route);

  final Uri url;
  final Map<String, String> headers;
  final MediaProxyRoute route;
  HttpResponse? latestRead;
  final active = <HttpResponse, HttpClient>{};

  void close() {
    latestRead = null;
    // Seek and preload can leave multiple reads pending on one route. Close
    // both ends even when a native decoder has stopped draining its socket.
    for (final entry in active.entries) {
      entry.key.deadline = Duration.zero;
      entry.value.close(force: true);
    }
    active.clear();
  }
}
