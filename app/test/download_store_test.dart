import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/download_store.dart';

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
    final media = File(directory.path + '/remote.txt');
    await store.enqueue(
      id: 'job-3',
      episodeId: 'tide-3',
      url: Uri.parse(
        'http://127.0.0.1:' + server.port.toString() + '/remote.txt',
      ),
      filePath: media.path,
    );
    await store.download('job-3');
    expect(store.jobs.single.state, DownloadState.completed);
    expect(await media.readAsString(), 'hello');
  });
}
