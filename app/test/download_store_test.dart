import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/download_store.dart';
import 'package:xingyu/proxy_settings.dart';

Future<DownloadState> _loadInIsolate(String path) => Isolate.run(() async {
  final store = DownloadStore(File(path));
  try {
    await store.load();
    return store.jobs.single.state;
  } finally {
    store.dispose();
  }
});

void main() {
  late Directory directory;
  late DownloadStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('xingyu-download-');
    store = DownloadStore(File('${directory.path}/downloads.json'));
    await store.load();
  });

  tearDown(() async {
    await store.pauseAll();
    store.dispose();
    await directory.delete(recursive: true);
  });

  Future<Uri> serve(void Function(HttpRequest) respond) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen(respond);
    return Uri.parse('http://127.0.0.1:${server.port}/video.mp4');
  }

  Future<File> queue(Uri url, {String prefix = '12345'}) async {
    final media = File.fromUri(directory.uri.resolve('video.mp4'));
    if (prefix.isNotEmpty) {
      await File('${media.path}.part').writeAsString(prefix);
    }
    await store.enqueue(
      id: 'video',
      episodeId: 'episode-1',
      url: url,
      filePath: media.path,
    );
    return media;
  }

  Future<DownloadStore> otherWindow() async {
    final other = DownloadStore(File('${directory.path}/downloads.json'));
    addTearDown(other.dispose);
    await other.load();
    return other;
  }

  test('5-9/20 stays resumable after failure and completes at 20', () async {
    final requests = <String?>[];
    final url = await serve((request) {
      requests.add(request.headers.value(HttpHeaders.rangeHeader));
      final response = request.response;
      if (requests.length == 2 || requests.length > 4) {
        response
          ..statusCode = HttpStatus.serviceUnavailable
          ..close();
        return;
      }
      final start = switch (requests.length) {
        1 => 5,
        3 => 10,
        _ => 15,
      };
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${start + 4}/20',
        )
        ..contentLength = 5
        ..write(start == 10 ? 'abcde' : '67890')
        ..close();
    });
    final media = await queue(url);
    await store.download('video');

    expect(store.jobs.single.state, DownloadState.failed);
    expect(store.jobs.single.bytes, 10);
    expect(store.jobs.single.total, 20);
    expect(await media.exists(), isFalse);
    final part = File('${media.path}.part');
    expect(await part.readAsString(), '1234567890');

    final restored = DownloadStore(File('${directory.path}/downloads.json'));
    addTearDown(restored.dispose);
    await restored.retry('video');
    await restored.download('video');
    expect(requests, ['bytes=5-', 'bytes=10-', 'bytes=10-', 'bytes=15-']);
    expect(restored.jobs.single.state, DownloadState.completed);
    expect(restored.jobs.single.bytes, 20);
    expect(await media.readAsString(), '1234567890abcde67890');
    expect(await part.exists(), isFalse);
  });

  for (final (name, range, body, chunked) in [
    ('missing header', null, '67890', false),
    ('malformed header', 'bytes 5-9/10 extra', '67890', false),
    ('wrong start', 'bytes 4-8/10', '67890', false),
    ('reversed bounds', 'bytes 5-4/10', '67890', false),
    ('zero total', 'bytes 5-9/0', '67890', false),
    ('end outside total', 'bytes 5-9/9', '67890', false),
    ('changed total', 'bytes 5-9/20', '67890', false),
    ('overflowing total', 'bytes 5-9/99999999999999999999', '67890', false),
    ('wrong content length', 'bytes 5-9/10', '6789', false),
    ('short body', 'bytes 5-9/10', '6789', true),
    ('oversized body', 'bytes 5-9/10', '678901', true),
  ]) {
    test('invalid 206 preserves verified prefix on $name', () async {
      final url = await serve((request) {
        final response = request.response
          ..statusCode = HttpStatus.partialContent;
        if (range != null) {
          response.headers.set(HttpHeaders.contentRangeHeader, range);
        }
        if (chunked) {
          response.headers.chunkedTransferEncoding = true;
        } else {
          response.contentLength = body.length;
        }
        response
          ..write(body)
          ..close();
      });
      final media = await queue(url);
      await store.markProgress('video', bytes: 5, total: 10);
      await store.download('video');
      expect(store.jobs.single.state, DownloadState.failed);
      expect(store.jobs.single.bytes, 5);
      expect(store.jobs.single.total, 10);
      expect(await File('${media.path}.part').readAsString(), '12345');
      expect(await media.exists(), isFalse);
    });
  }

  test('validates zero offset and never promotes an unknown total', () async {
    final requests = <String?>[];
    final url = await serve((request) {
      requests.add(request.headers.value(HttpHeaders.rangeHeader));
      final range = switch (requests.length) {
        1 => 'bytes 5-9/10',
        2 => 'bytes 0-4/*',
        _ => 'bytes 5-9/10',
      };
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, range)
        ..headers.chunkedTransferEncoding = true
        ..write(requests.length == 2 ? '12345' : '67890')
        ..close();
    });
    final media = await queue(url, prefix: '');
    await store.download('video');
    expect(store.jobs.single.state, DownloadState.failed);
    expect(store.jobs.single.bytes, 0);
    await store.download('video');
    expect(store.jobs.single.state, DownloadState.paused);
    expect(store.jobs.single.total, 0);
    expect(await File('${media.path}.part').readAsString(), '12345');
    expect(await media.exists(), isFalse);
    await store.download('video');
    expect(requests, [null, null, 'bytes=5-']);
    expect(await media.readAsString(), '1234567890');
  });

  test('HTTP 200 restarts a previous range from zero', () async {
    final url = await serve((request) {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.chunkedTransferEncoding = true
        ..write('new file')
        ..close();
    });
    final media = await queue(url);
    await store.markProgress('video', bytes: 5, total: 20);
    await store.download('video');
    expect(store.jobs.single.state, DownloadState.completed);
    expect(store.jobs.single.total, 8);
    expect(await media.readAsString(), 'new file');
    expect(await File('${media.path}.part').exists(), isFalse);
  });

  test('pausing a replacement 200 keeps the previous prefix', () async {
    final url = await serve((request) {
      request.response
        ..statusCode = HttpStatus.ok
        ..bufferOutput = false
        ..contentLength = 8
        ..add(ascii.encode('new'))
        ..flush();
    });
    final media = await queue(url);
    await store.markProgress('video', bytes: 5, total: 20);
    store.addListener(() {
      if (store.jobs.single.bytes == 3) unawaited(store.pause('video'));
    });
    await store.download('video').timeout(const Duration(seconds: 5));
    expect(store.jobs.single.state, DownloadState.paused);
    expect(store.jobs.single.bytes, 5);
    expect(store.jobs.single.total, 20);
    expect(await File('${media.path}.part').readAsString(), '12345');
    expect(await File('${media.path}.part.restart').exists(), isFalse);
    expect(await media.exists(), isFalse);
  });

  test('refreshing a pending URL cannot splice files across sources', () async {
    final requests = <String?>[];
    final url = await serve((request) {
      requests.add(request.headers.value(HttpHeaders.rangeHeader));
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 0-4/5')
        ..write('fresh')
        ..close();
    });
    final media = await queue(url.replace(path: '/expired'));
    await store.markProgress('video', bytes: 5, total: 100);
    await store.fail('video', 'expired');
    await store.enqueue(
      id: 'video',
      episodeId: 'episode-1',
      url: url,
      filePath: media.path,
      sourceId: 'online',
      title: '潮汐',
      episodeTitle: '潮起',
      dramaId: 'drama-1',
    );
    final restored = DownloadStore(File('${directory.path}/downloads.json'));
    addTearDown(restored.dispose);
    await restored.download('video');
    final job = restored.jobs.single;
    expect(job.url, url);
    expect(requests, [null]);
    expect(job.state, DownloadState.completed);
    expect(await media.readAsString(), 'fresh');
    expect(job.sourceId, 'online');
    expect(job.title, '潮汐');
    expect(job.episodeTitle, '潮起');
    expect(job.dramaId, 'drama-1');
  });

  test('a stale window resumes only the latest representation', () async {
    final requests = <String>[];
    final url = await serve((request) {
      requests.add(request.uri.path);
      expect(request.headers.value(HttpHeaders.rangeHeader), 'bytes=5-');
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 5-9/10')
        ..write(request.uri.path == '/new' ? 'YYYYY' : 'XXXXX')
        ..close();
    });
    final media = await queue(url, prefix: 'AAAAA');
    final staleRemover = await otherWindow();
    final refreshed = await otherWindow();
    final updatedUrl = url.replace(path: '/new');
    await refreshed.enqueue(
      id: 'video',
      episodeId: 'episode-1',
      url: updatedUrl,
      filePath: media.path,
    );
    final part = File('${media.path}.part');
    await part.writeAsString('BBBBB');
    await refreshed.markProgress('video', bytes: 5, total: 10);
    await refreshed.pause('video');
    await expectLater(staleRemover.remove('video'), throwsStateError);
    expect(await part.readAsString(), 'BBBBB');
    await store.download('video');
    expect(requests, ['/new']);
    expect(await media.readAsString(), 'BBBBBYYYYY');
    expect(store.jobs.single.state, DownloadState.completed);
    expect((await otherWindow()).jobs.single.url, updatedUrl);
  });

  test('stale transitions and transfers cannot revive a deleted job', () async {
    var requests = 0;
    final url = await serve((request) {
      requests++;
      request.response
        ..write('old')
        ..close();
    });
    final media = await queue(url);
    final stale = await otherWindow();
    await (await otherWindow()).remove('video');
    await expectLater(store.download('video'), throwsStateError);
    await expectLater(stale.retry('video'), throwsStateError);
    expect(requests, 0);
    expect(await media.exists(), isFalse);
    expect(await File('${media.path}.part').exists(), isFalse);
    expect((await otherWindow()).jobs, isEmpty);
  });

  test('a failed write cannot leak into an unrelated commit', () async {
    final url = Uri.parse('https://example.test/one.mp4');
    await queue(url);
    final other = await otherWindow();
    final blocker = Directory('${directory.path}/downloads.json.tmp');
    await blocker.create();
    await expectLater(
      store.fail('video', 'failed'),
      throwsA(isA<FileSystemException>()),
    );
    expect(store.jobs.single.state, DownloadState.queued);
    await blocker.delete();
    await other.remove('video');
    await store.enqueue(
      id: 'second',
      episodeId: 'episode-2',
      url: url,
      filePath: '${directory.path}/second.mp4',
    );
    expect((await otherWindow()).jobs.single.id, 'second');
  });

  test(
    'loading an abandoned transfer preserves its available prefix',
    () async {
      await queue(Uri.parse('https://example.test/one.mp4'));
      await store.markProgress('video', bytes: 4, total: 10);
      final recovered = (await otherWindow()).jobs.single;
      expect(recovered.state, DownloadState.paused);
      expect(recovered.bytes, 5);
      expect(recovered.total, 10);
      expect((await otherWindow()).jobs.single.state, DownloadState.paused);
    },
  );

  test('load and competing mutations leave a live transfer alone', () async {
    final started = Completer<void>();
    final finish = Completer<void>();
    final url = await serve((request) async {
      final response = request.response
        ..bufferOutput = false
        ..contentLength = 10
        ..write('12345');
      await response.flush();
      await finish.future;
      response
        ..write('67890')
        ..close();
    });
    final media = await queue(url, prefix: '');
    store.addListener(() {
      if (store.jobs.first.bytes == 5 && !started.isCompleted) {
        started.complete();
      }
    });
    final transfer = store.download('video');
    try {
      await started.future.timeout(const Duration(seconds: 5));
      final other = await otherWindow();
      expect(other.jobs.single.state, DownloadState.downloading);
      if (Platform.isWindows) {
        // A separate isolate cannot see the in-memory lock registry.
        final path = '${directory.path}/downloads.json';
        expect(await _loadInIsolate(path), DownloadState.downloading);
      }
      await other.pauseAll();
      await expectLater(other.download('video'), throwsStateError);
      await expectLater(other.remove('video'), throwsStateError);
      await expectLater(
        other.enqueue(
          id: 'video',
          episodeId: 'episode-1',
          url: url.replace(path: '/different'),
          filePath: media.path,
        ),
        throwsStateError,
      );
      await expectLater(
        other.enqueue(
          id: 'alias',
          episodeId: 'episode-2',
          url: url,
          filePath: media.path,
        ),
        throwsFormatException,
      );
      await other.enqueue(
        id: 'second',
        episodeId: 'episode-2',
        url: url,
        filePath: '${directory.path}/second.mp4',
      );
      expect(other.jobs.first.state, DownloadState.downloading);
    } finally {
      finish.complete();
      await transfer;
    }
    expect(await media.readAsString(), '1234567890');
    final saved = await otherWindow();
    expect(saved.jobs.map((e) => e.id), ['video', 'second']);
    expect(saved.jobs.first.state, DownloadState.completed);
  });

  test('pausing an incomplete response saves the prefix and resumes', () async {
    final requests = <String?>[];
    final url = await serve((request) {
      requests.add(request.headers.value(HttpHeaders.rangeHeader));
      if (requests.length == 1) {
        request.response
          ..statusCode = HttpStatus.ok
          ..bufferOutput = false
          ..contentLength = 10
          ..add(ascii.encode('12345'))
          ..flush();
        return;
      }
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 5-9/10')
        ..write('67890')
        ..close();
    });
    final media = await queue(url, prefix: '');
    final received = Completer<void>();
    store.addListener(() {
      if (store.jobs.single.bytes == 5 && !received.isCompleted) {
        received.complete();
      }
    });
    final transfer = store.download('video');
    await received.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => fail('No body bytes received'),
    );
    await store
        .pause('video')
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => fail('Pause did not release the client'),
        );
    await transfer;
    expect(store.jobs.single.state, DownloadState.paused);
    expect(await media.exists(), isFalse);
    expect(await File('${media.path}.part').readAsString(), '12345');
    await store.resume('video');
    await store.download('video');
    expect(requests, [null, 'bytes=5-']);
    expect(await media.readAsString(), '1234567890');
  });

  test('offline file checks require current completed, intact media', () async {
    final media = await queue(
      Uri.parse('https://example.test/clip.mp4'),
      prefix: '',
    );
    await media.writeAsString('hello');
    final unavailable = throwsA(
      isA<DownloadPlaybackException>().having(
        (error) => error.message,
        'public message',
        isNot(contains(directory.path)),
      ),
    );
    await expectLater(store.playableFile('video'), unavailable);
    await store.complete('video', total: 5);
    final metadata = File('${directory.path}/downloads.json');
    final record = jsonDecode(await metadata.readAsString()) as Map;
    final item = (record['jobs'] as List).single as Map;
    for (final key in ['sourceId', 'title', 'episodeTitle', 'dramaId']) {
      item.remove(key);
    }
    await metadata.writeAsString(jsonEncode(record));
    final restored = DownloadStore(metadata);
    addTearDown(restored.dispose);
    final file = await restored.playableFile('video');
    expect(restored.jobs.single.sourceId, isEmpty);
    expect(await file.readAsString(), 'hello');
    await media.writeAsString('hell');
    await expectLater(restored.playableFile('video'), unavailable);
    await media.delete();
    await expectLater(restored.playableFile('video'), unavailable);
    await Directory(media.path).create();
    await expectLater(restored.playableFile('video'), unavailable);
    await Directory(media.path).delete();
    await store.remove('video');
    await media.writeAsString('other');
    await expectLater(restored.playableFile('video'), unavailable);
    await expectLater(store.playableFile('video'), unavailable);
  });

  test(
    'offline playback and removal stay inside the profile directory',
    () async {
      final allowed = await Directory.fromUri(directory.uri.resolve('allowed/'))
          .create();
      final other = await Directory.fromUri(directory.uri.resolve('other/'))
          .create();
      final media = await File.fromUri(other.uri.resolve('clip.mp4'))
          .writeAsString('other');
      final redirect = Link.fromUri(allowed.uri.resolve('redirect'));
      if (Platform.isWindows) {
        // Directory junctions work without administrator rights or Developer Mode.
        final result = await Process.run(
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            r'New-Item -ItemType Junction -Path $env:TEST_LINK -Target $env:TEST_TARGET -ErrorAction Stop',
          ],
          environment: {'TEST_LINK': redirect.path, 'TEST_TARGET': other.path},
        );
        expect(result.exitCode, 0, reason: result.stderr.toString());
      } else {
        await redirect.create(other.path);
      }
      final guarded = DownloadStore(
        File.fromUri(directory.uri.resolve('guarded.json')),
        mediaDirectory: allowed,
      );
      addTearDown(guarded.dispose);
      await guarded.enqueue(
        id: 'video',
        episodeId: 'episode-1',
        url: Uri.parse('https://example.test/clip.mp4'),
        filePath: File.fromUri(allowed.uri.resolve('redirect/clip.mp4')).path,
      );
      await guarded.complete('video', total: 5);
      await expectLater(
        guarded.playableFile('video'),
        throwsA(isA<DownloadPlaybackException>()),
      );
      await guarded.remove('video');
      expect(await media.readAsString(), 'other');
      expect(guarded.jobs, isEmpty);
    },
  );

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
