import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/proxy_image.dart';
import 'package:xingyu/proxy_settings.dart';

void main() {
  test(
    'poster bytes use the active HTTP proxy and Basic credentials',
    () async {
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <HttpRequest>[];
      final completion = Completer<void>();
      proxy.listen((request) async {
        requests.add(request);
        final credentials = base64Encode(utf8.encode('poster:secret'));
        final expected = 'Basic $credentials';
        if (request.headers.value('proxy-authorization') != expected) {
          request.response.statusCode = HttpStatus.proxyAuthenticationRequired;
          request.response.headers.set(
            'proxy-authenticate',
            'Basic realm="poster-fixture"',
          );
        } else {
          request.response.statusCode = HttpStatus.ok;
          request.response.add([1, 2, 3, 4]);
          if (!completion.isCompleted) completion.complete();
        }
        await request.response.close();
      });

      try {
        final bytes = await fetchProxyImage(
          Uri.parse('http://poster.example.test/cover.jpg'),
          ProxySettings(
            mode: ProxyMode.manual,
            host: '127.0.0.1',
            port: proxy.port,
            username: 'poster',
            password: 'secret',
          ),
        );
        await completion.future.timeout(const Duration(seconds: 2));

        expect(bytes, [1, 2, 3, 4]);
        expect(requests, hasLength(2));
        expect(
          requests.last.uri.toString(),
          'http://poster.example.test/cover.jpg',
        );
        final credentials = base64Encode(utf8.encode('poster:secret'));
        expect(
          requests.last.headers.value('proxy-authorization'),
          'Basic $credentials',
        );
      } finally {
        await proxy.close(force: true);
      }
    },
  );

  test(
    'poster proxy failure does not expose credentials or source URL',
    () async {
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      proxy.listen((request) async {
        request.response.statusCode = HttpStatus.proxyAuthenticationRequired;
        request.response.headers.set(
          'proxy-authenticate',
          'Basic realm="poster-fixture"',
        );
        await request.response.close();
      });

      try {
        await expectLater(
          fetchProxyImage(
            Uri.parse('http://poster.example.test/cover.jpg?token=private'),
            ProxySettings(
              mode: ProxyMode.manual,
              host: '127.0.0.1',
              port: proxy.port,
              username: 'poster',
              password: 'secret',
            ),
          ),
          throwsA(
            isA<ProxyImageException>()
                .having(
                  (error) => error.toString(),
                  'message',
                  isNot(contains('secret')),
                )
                .having(
                  (error) => error.toString(),
                  'message',
                  isNot(contains('private')),
                ),
          ),
        );
      } finally {
        await proxy.close(force: true);
      }
    },
  );
}
