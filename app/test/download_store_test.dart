import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/download_store.dart';
import 'package:xingyu/proxy_settings.dart';

void main() {
  late Directory directory;
  late DownloadStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('xingyu-download-');
    store = DownloadStore(File('${directory.path}/downloads.json'));
    await store.load();
  });

  tearDown(() async {
    store.dispose();
    await directory.delete(recursive: true);
  });

  test('job state survives restart and supports pause resume retry', () async {
    await store.enqueue(
      id: 'job-1',
      episodeId: 'tide-1',
      url: Uri.parse('https://example.test/tide.mp4'),
      filePath: '${directory.path}/tide.mp4',
    );
    await store.markProgress('job-1', bytes: 10, total: 100);
    await store.pause('job-1');
    await store.resume('job-1');
    await store.fail('job-1', 'network');
    await store.retry('job-1');

    final restarted = DownloadStore(File('${directory.path}/downloads.json'));
    addTearDown(restarted.dispose);
    await restarted.load();
    expect(restarted.jobs.single.state, DownloadState.queued);
    expect(restarted.jobs.single.bytes, 10);
  });

  test('completed job is deleted with its media file', () async {
    final media = File('${directory.path}/done.mp4')..writeAsStringSync('x');
    await store.enqueue(
      id: 'job-2',
      episodeId: 'tide-2',
      url: Uri.parse('https://example.test/done.mp4'),
      filePath: media.path,
    );
    await store.complete('job-2', total: 1);
    await store.remove('job-2');
    expect(store.jobs, isEmpty);
    expect(media.existsSync(), isFalse);
  });

  test('downloads an HTTP file and persists completed state', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.text
        ..write('hello')
        ..close();
    });
    final media = File('${directory.path}/remote.txt');
    await store.enqueue(
      id: 'job-3',
      episodeId: 'tide-3',
      url: Uri.parse('http://127.0.0.1:${server.port}/remote.txt'),
      filePath: media.path,
    );
    await store.download('job-3');
    expect(store.jobs.single.state, DownloadState.completed);
    expect(await media.readAsString(), 'hello');
  });

  test('downloads through the active profile proxy', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(proxy.close);
    String? requestedHost;
    proxy.listen((request) {
      requestedHost = request.headers.host;
      request.response
        ..statusCode = HttpStatus.ok
        ..write('proxied')
        ..close();
    });

    final proxySettings = ProxySettings(
      mode: ProxyMode.manual,
      host: '127.0.0.1',
      port: proxy.port,
    );
    final proxyStore = DownloadStore(
      File.fromUri(directory.uri.resolve('proxy-downloads.json')),
      mediaDirectory: directory,
      proxySettings: proxySettings,
    );
    addTearDown(proxyStore.dispose);
    await proxyStore.load();
    final media = File.fromUri(directory.uri.resolve('proxied.txt'));
    await proxyStore.enqueue(
      id: 'job-proxy',
      episodeId: 'tide-proxy',
      url: Uri.parse('http://upstream.invalid/proxied.txt'),
      filePath: media.path,
    );

    await proxyStore.download('job-proxy');

    expect(requestedHost, 'upstream.invalid');
    expect(proxyStore.jobs.single.state, DownloadState.completed);
    expect(await media.readAsString(), 'proxied');
  });

  test('invalid manual proxy fails without connecting directly', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var requestCount = 0;
    server.listen((request) {
      requestCount++;
      request.response
        ..statusCode = HttpStatus.ok
        ..write('must not bypass proxy')
        ..close();
    });

    final guarded = DownloadStore(
      File.fromUri(directory.uri.resolve('invalid-proxy-downloads.json')),
      mediaDirectory: directory,
      proxySettings: ProxySettings(
        mode: ProxyMode.manual,
        host: 'invalid host',
        port: server.port,
      ),
    );
    addTearDown(guarded.dispose);
    await guarded.load();
    await guarded.enqueue(
      id: 'job-invalid-proxy',
      episodeId: 'tide-invalid-proxy',
      url: Uri.parse('http://127.0.0.1:${server.port}/private.txt'),
      filePath: File.fromUri(directory.uri.resolve('private.txt')).path,
    );

    await guarded.download('job-invalid-proxy');

    expect(requestCount, 0);
    expect(guarded.jobs.single.state, DownloadState.failed);
  });

  test('resumes a partial transfer with only the remaining bytes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((request) async {
      if (request.headers.value(HttpHeaders.rangeHeader) != 'bytes=5-') {
        request.response
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..close();
        return;
      }
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 5-9/10')
        ..contentLength = 5
        ..add([6, 7, 8, 9, 10])
        ..close();
    });

    final media = File('${directory.path}/resume.bin');
    await File('${media.path}.part').writeAsBytes([1, 2, 3, 4, 5]);
    await store.enqueue(
      id: 'job-resume',
      episodeId: 'tide-4',
      url: Uri.parse('http://127.0.0.1:${server.port}/resume'),
      filePath: media.path,
    );
    await store.download('job-resume');
    expect(store.jobs.single.state, DownloadState.completed);
    expect(await media.readAsBytes(), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  });

  test('download queue rejects a path outside its profile directory', () async {
    final outside = File('${directory.parent.path}/outside.mp4');
    await expectLater(
      store.enqueue(
        id: 'outside',
        episodeId: 'tide-5',
        url: Uri.parse('https://example.test/outside.mp4'),
        filePath: outside.path,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('separate store instances preserve each other jobs', () async {
    final second = DownloadStore(File('${directory.path}/downloads.json'));
    await second.load();
    await store.enqueue(
      id: 'job-a',
      episodeId: 'tide-6',
      url: Uri.parse('https://example.test/a.mp4'),
      filePath: '${directory.path}/a.mp4',
    );
    await second.enqueue(
      id: 'job-b',
      episodeId: 'tide-7',
      url: Uri.parse('https://example.test/b.mp4'),
      filePath: '${directory.path}/b.mp4',
    );
    second.dispose();

    final restored = DownloadStore(File('${directory.path}/downloads.json'));
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.jobs.map((job) => job.id).toSet(), {'job-a', 'job-b'});
  });
}
