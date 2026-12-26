import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'proxy_settings.dart';

/// A loopback URL and its registered upstream request.
class MediaProxyRoute {
  MediaProxyRoute._(this.uri, this._release);

  final Uri uri;
  final Future<void> Function() _release;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _release();
  }
}

/// Relays native-player HTTP requests through the active profile's proxy.
class MediaProxyServer {
  MediaProxyServer(this._settings);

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

    final server = await _ensureServer();
    final token = _newToken();
    _routes[token] = _MediaSource(url, Map.unmodifiable(headers));
    return MediaProxyRoute._(
      Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
        // Media Foundation selects its MP4 byte-stream handler from the URL
        // suffix before it has seen the response headers. Keep the token as
        // the route key and add a harmless hint for native Windows playback.
        path: '/$token.mp4',
      ),
      () async {
        _routes.remove(token);
      },
    );
  }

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
    if (segments.length != 1) {
      await _respond(request.response, HttpStatus.notFound);
      return;
    }
    final token = segments.single.endsWith('.mp4')
        ? segments.single.substring(0, segments.single.length - 4)
        : segments.single;
    final source = _routes[token];
    if (source == null) {
      await _respond(request.response, HttpStatus.notFound);
      return;
    }

    final client = HttpClient()..autoUncompress = false;
    applyProxy(client, _settings);
    try {
      final upstreamRequest = await client
          .openUrl(request.method, source.url)
          .timeout(_connectTimeout);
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
      request.response.statusCode = upstream.statusCode;
      for (final name in _responseHeaders) {
        for (final value in upstream.headers[name] ?? const <String>[]) {
          request.response.headers.add(name, value);
        }
      }
      if (request.method == 'HEAD') {
        await upstream.drain<void>();
        await request.response.close();
        return;
      }
      await request.response.addStream(upstream);
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        request.response.headers.contentType = ContentType.text;
        request.response.write('媒体请求失败');
        await request.response.close();
      } catch (_) {
        // The native player may have closed its local connection already.
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _respond(HttpResponse response, int statusCode) async {
    response.statusCode = statusCode;
    await response.close();
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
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

class _MediaSource {
  const _MediaSource(this.url, this.headers);

  final Uri url;
  final Map<String, String> headers;
}
