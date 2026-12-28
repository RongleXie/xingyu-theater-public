import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/media_proxy.dart';
import 'package:xingyu/proxy_settings.dart';

Future<void> _serveRange(SendPort ready) async {
  final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  ready.send(origin.port);
  await for (final request in origin) {
    final response = request.response;
    if (request.headers.value(HttpHeaders.rangeHeader) == 'bytes=2-') {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 2-3/4');
      response.contentLength = 2;
      response.write('cd');
    }
    await response.close();
    break;
  }
  await origin.close(force: true);
}

void main() {
  const direct = ProxySettings(mode: ProxyMode.direct);
  const deadline = Duration(seconds: 4);

  test('a native synchronous seek can read while Flutter is blocked', () async {
    final ready = ReceivePort();
    addTearDown(ready.close);
    final origin = await Isolate.spawn(_serveRange, ready.sendPort);
    addTearDown(() => origin.kill(priority: Isolate.immediate));
    final port = await ready.first.timeout(deadline) as int;
    final relay = MediaProxyServer(direct, runInIsolate: true);
    addTearDown(relay.close);
    final route = await relay.open(Uri.parse('http://127.0.0.1:$port/'), {});
    final uri = route.uri;
    final socket = RawSynchronousSocket.connectSync(uri.host, uri.port);
    addTearDown(socket.closeSync);
    // No await until the full response arrives. A UI-isolate relay stalls here.
    socket.writeFromSync(
      ascii.encode(
        'GET ${uri.path} HTTP/1.1\r\nHost: ${uri.authority}\r\n'
        'Range: bytes=2-\r\nConnection: close\r\n\r\n',
      ),
    );
    final elapsed = Stopwatch()..start();
    var response = '';
    while (!response.endsWith('\r\n\r\ncd') && elapsed.elapsed < deadline) {
      final count = socket.available();
      if (count > 0) {
        response += ascii.decode(socket.readSync(count)!);
      } else {
        sleep(const Duration(milliseconds: 5));
      }
    }
    expect(response, startsWith('HTTP/1.1 206 '));
    expect(response, endsWith('\r\n\r\ncd'));
  });

  test('closing during worker startup cancels all pending opens', () async {
    final relay = MediaProxyServer(direct, runInIsolate: true);
    final url = Uri.parse('http://127.0.0.1/');
    final opening = [
      for (var i = 0; i < 2; i++)
        expectLater(relay.open(url, {}), throwsStateError),
    ];
    await relay.close().timeout(deadline);
    await Future.wait(opening).timeout(deadline);
    await expectLater(relay.open(url, {}), throwsStateError);
  });

  test(
    'a headerless MP4 route streams from zero and seeks via Range',
    () async {
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => origin.close(force: true));
      final ranges = <String?>[];
      origin.listen((request) async {
        final range = request.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range);
        final response = request.response;
        response.headers.contentType = ContentType('video', 'mp4');
        response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        if (range != null) {
          response.statusCode = HttpStatus.partialContent;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 2-3/4');
        }
        response.contentLength = range == null ? 4 : 2;
        response.add(range == null ? [0, 1, 2, 3] : [2, 3]);
        await response.close();
      });
      final relay = MediaProxyServer(direct);
      addTearDown(relay.close);
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      final route = await relay.open(
        Uri.parse('http://127.0.0.1:${origin.port}/video?source=private'),
        const {},
      );
      final uri = route.uri;
      expect(uri.host, '127.0.0.1');
      expect(uri.path, matches(r'^/[a-zA-Z0-9_-]{32}\.mp4$'));
      expect(uri.hasQuery, isFalse);
      final full = await (await client.getUrl(uri)).close();
      expect(full.statusCode, HttpStatus.ok);
      expect(full.contentLength, 4);
      expect(full.headers.contentType?.mimeType, 'video/mp4');
      expect(await full.expand((chunk) => chunk).toList(), [0, 1, 2, 3]);
      final seek = await client.getUrl(uri);
      seek.headers.set(HttpHeaders.rangeHeader, 'bytes=2-');
      final partial = await seek.close();
      expect(partial.statusCode, HttpStatus.partialContent);
      expect(partial.contentLength, 2);
      expect(
        partial.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 2-3/4',
      );
      expect(await partial.expand((chunk) => chunk).toList(), [2, 3]);
      final bare = uri.replace(path: uri.path.split('.').first);
      final rejected = await (await client.getUrl(bare)).close();
      expect(rejected.statusCode, HttpStatus.notFound);
      await rejected.drain<void>();
      expect(ranges, [null, 'bytes=2-']);
    },
  );

  test('upstream disconnect before headers returns a generic 502', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => origin.close(force: true));
    var recovered = false;
    origin.listen((request) async {
      if (recovered) {
        request.response.write('ok');
        await request.response.close();
        return;
      }
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    final relay = MediaProxyServer(direct, runInIsolate: false);
    addTearDown(relay.close);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    final route = await relay.open(
      Uri.parse('http://127.0.0.1:${origin.port}/video?source=private'),
      const {},
    );
    final response = await (await client.getUrl(route.uri))
        .close()
        .timeout(deadline);
    expect(response.statusCode, HttpStatus.badGateway);
    expect(response.headers.contentType?.mimeType, 'text/plain');
    expect(response.contentLength, utf8.encode('媒体请求失败').length);
    final bytes = await response
        .expand((chunk) => chunk)
        .toList()
        .timeout(deadline);
    expect(utf8.decode(bytes), '媒体请求失败');
    expect(route.readFailure, MediaReadFailure.interrupted);
    recovered = true;
    final retry = await (await client.getUrl(route.uri)).close();
    await retry.drain<void>();
    expect(route.readFailure, isNull);
  });

  test('an old GET cannot report a read failure after a new Range', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => origin.close(force: true));
    final pending = Completer<Socket>();
    origin.listen((request) async {
      if (request.headers.value(HttpHeaders.rangeHeader) == null) {
        pending.complete(
          await request.response.detachSocket(writeHeaders: false),
        );
        return;
      }
      request.response.statusCode = HttpStatus.partialContent;
      request.response.write('ok');
      await request.response.close();
    });
    final relay = MediaProxyServer(direct, runInIsolate: false);
    addTearDown(relay.close);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    final route = await relay.open(
      Uri.parse('http://127.0.0.1:${origin.port}/'),
      const {},
    );
    final old = (await client.getUrl(route.uri)).close();
    final socket = await pending.future.timeout(deadline);
    final next = await client.getUrl(route.uri);
    next.headers.set(HttpHeaders.rangeHeader, 'bytes=20-');
    final response = await next.close().timeout(deadline);
    await response.drain<void>();
    socket.destroy();
    final stale = await old.timeout(deadline);
    expect(stale.statusCode, HttpStatus.badGateway);
    await stale.drain<void>();
    expect(route.readFailure, isNull);
  });

  for (final action in ['route close', 'server close', 'read timeout']) {
    test('$action interrupts outstanding relay reads', () async {
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => origin.close(force: true));
      final pending = <Socket>[];
      addTearDown(() {
        for (final socket in pending) {
          socket.destroy();
        }
      });
      final idleTimeout = action == 'read timeout';
      final waiting = Completer<void>();
      final disconnected = Completer<void>();
      var closed = 0;
      origin.listen((request) async {
        if (request.uri.path == '/other') {
          request.response.write('ok');
          await request.response.close();
          return;
        }
        // Observe the peer's actual socket closure even before sending headers.
        final socket = await request.response.detachSocket(writeHeaders: false);
        pending.add(socket);
        socket.listen(
          null,
          onError: (_) {},
          onDone: () {
            if (++closed == (idleTimeout ? 1 : 2)) disconnected.complete();
          },
        );
        if (request.headers.value(HttpHeaders.rangeHeader) == null) {
          socket.write('HTTP/1.1 200 OK\r\nContent-Length: 128\r\n\r\nx');
          await socket.flush();
        } else {
          waiting.complete();
        }
      });
      final relay = MediaProxyServer(
        direct,
        runInIsolate: true,
        readTimeout: idleTimeout
            ? const Duration(milliseconds: 500)
            : deadline * 2,
      );
      addTearDown(relay.close);
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      final base = Uri.parse('http://127.0.0.1:${origin.port}/');
      final routes = await Future.wait([
        relay.open(base.resolve('stall'), const {}),
        relay.open(base.resolve('other'), const {}),
      ]);
      final [route, other] = routes;
      expect(route.uri.port, other.uri.port);
      expect(route.uri.path, isNot(other.uri.path));
      final body = await (await client.getUrl(route.uri))
          .close()
          .timeout(deadline);
      expect(body.contentLength, 128);
      final first = Completer<void>();
      final interrupted = expectLater(
        body.map((bytes) {
          expect(bytes, [120]);
          first.complete();
        }).drain<void>(),
        throwsA(isA<IOException>()),
      );
      await first.future.timeout(deadline);
      if (!idleTimeout) {
        final seek = await client.getUrl(route.uri);
        seek.headers.set(HttpHeaders.rangeHeader, 'bytes=20-');
        final rejected = expectLater(seek.close(), throwsA(isA<IOException>()));
        await waiting.future.timeout(deadline);
        await (action == 'route close' ? route.close() : relay.close()).timeout(
          deadline,
        );
        await rejected.timeout(deadline);
      }
      await interrupted.timeout(deadline);
      await disconnected.future.timeout(deadline);
      expect(other.readFailure, isNull);
      expect(route.readFailure, idleTimeout ? MediaReadFailure.timeout : null);
      if (action != 'server close') {
        if (!idleTimeout) {
          final expired = await (await client.getUrl(route.uri)).close();
          expect(expired.statusCode, HttpStatus.notFound);
          await expired.drain<void>();
        }
        final independent = await (await client.getUrl(other.uri)).close();
        expect(independent.statusCode, HttpStatus.ok);
        expect(
          await independent.expand((chunk) => chunk).toList(),
          'ok'.codeUnits,
        );
      }
    });
  }

  test(
    'media relay forwards Range, source headers, and 206 response headers',
    () async {
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? requestedRange;
      String? requestedReferer;
      proxy.listen((request) async {
        requestedRange = request.headers.value(HttpHeaders.rangeHeader);
        requestedReferer = request.headers.value(HttpHeaders.refererHeader);
        request.response.statusCode = HttpStatus.partialContent;
        request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        request.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes 10-19/100',
        );
        request.response.headers.set(HttpHeaders.contentLengthHeader, '10');
        request.response.headers.set(
          HttpHeaders.contentTypeHeader,
          'video/mp4',
        );
        request.response.add(List<int>.generate(10, (index) => index + 10));
        await request.response.close();
      });

      final relay = MediaProxyServer(
        ProxySettings(
          mode: ProxyMode.manual,
          host: '127.0.0.1',
          port: proxy.port,
        ),
        runInIsolate: true,
      );
      final client = HttpClient();
      MediaProxyRoute? route;
      try {
        route = await relay.open(
          Uri.parse('http://media.example.test/episode.mp4'),
          {'Referer': 'https://player.example.test/'},
        );
        expect(route.uri.host, '127.0.0.1');
        expect(route.uri.path, endsWith('.mp4'));
        final request = await client.getUrl(route.uri);
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=10-19');
        final response = await request.close();
        final body = await response.fold<List<int>>(
          <int>[],
          (bytes, chunk) => bytes..addAll(chunk),
        );

        expect(response.statusCode, HttpStatus.partialContent);
        expect(response.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          'bytes 10-19/100',
        );
        expect(
          response.headers.value(HttpHeaders.contentTypeHeader),
          'video/mp4',
        );
        expect(body, List<int>.generate(10, (index) => index + 10));
        expect(requestedRange, 'bytes=10-19');
        expect(requestedReferer, 'https://player.example.test/');

        await route.close();
        final expired = await client.getUrl(route.uri);
        expect((await expired.close()).statusCode, HttpStatus.notFound);
      } finally {
        await route?.close();
        client.close(force: true);
        await relay.close();
        await proxy.close(force: true);
      }
    },
  );

  test(
    'invalid proxy configuration fails before opening a media route',
    () async {
      final relay = MediaProxyServer(
        const ProxySettings(mode: ProxyMode.manual, host: '', port: 0),
      );
      expect(
        () =>
            relay.open(Uri.parse('https://media.example.test/a.mp4'), const {}),
        throwsFormatException,
      );
      await relay.close();
    },
  );
}
