import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/media_proxy.dart';
import 'package:xingyu/proxy_settings.dart';

void main() {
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
