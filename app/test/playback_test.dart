import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/main.dart';

class _Source implements OnlineSource {
  _Source(this.lookup);
  final Future<Uri> Function(Episode) lookup;
  @override
  Future<Uri> resolve(Episode episode) => lookup(episode);
  @override
  Future<List<Drama>> load() => throw UnimplementedError();
}

class _Player extends ValueNotifier<VideoPlayerValue>
    implements PlaybackBackend {
  _Player() : super(const VideoPlayerValue(duration: Duration(seconds: 30)));

  final started = Completer<void>();
  Completer<void>? waitFor;
  Completer<void>? disposing;
  final startedDisposal = Completer<void>();
  int disposalAttempts = 0;
  bool closed = false;
  bool broken = false;
  int plays = 0;
  double rate = 1;
  @override
  Future<void> setSpeed(double speed) async {
    rate = speed;
  }

  @override
  Future<void> initialize() async {
    started.complete();
    if (waitFor != null) await waitFor!.future;
    if (broken) throw StateError('invalid video');
    if (!closed) value = value.copyWith(isInitialized: true);
  }

  @override
  Future<void> play() async {
    plays++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position, isCompleted: false);
  }

  @override
  Widget get surface => const Text('video');

  @override
  Future<void> dispose() async {
    disposalAttempts++;
    if (!startedDisposal.isCompleted) startedDisposal.complete();
    if (disposing != null) await disposing!.future;
    closed = true;
    super.dispose();
  }
}

class _OneShotController extends VideoPlayerController {
  _OneShotController() : super.asset('unused.mp4');

  int disposalAttempts = 0;

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(seconds: 30),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);

  @override
  Future<void> dispose() async {
    await super.dispose();
    if (++disposalAttempts == 1) throw StateError('native teardown failed');
  }
}

class _MemoryLibrary extends Library {
  _MemoryLibrary() : super(File('unused.json'));
  bool fail = false;
  final positions = <String, int>{};
  @override
  Future<ProgressSession> beginProgressSession(String id) async =>
      ProgressSession(revision: ++revision, seconds: positions[id] ?? 0);
  int revision = 0;
  @override
  Future<bool> saveProgressForSession(String id, int seconds, int owner) async {
    if (fail) throw const FileSystemException('write failed');
    if (owner != revision) return false;
    positions[id] = seconds;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Playback playback;
  late Library library;
  late Directory directory;
  late List<Episode> episodes;
  late List<_Player> queue;
  late Catalog catalog;

  setUp(() {
    catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
    episodes = catalog.items.first.episodes;
    queue = [_Player(), _Player(), _Player()];
    directory = Directory.systemTemp.createTempSync('xingyu-playback-');
    library = Library(File('${directory.path}/library.json'));
    playback = Playback(library, catalog, factory: (_) => queue.removeAt(0));
  });

  tearDown(() async {
    await playback.close();
    playback.dispose();
    library.dispose();
    await directory.delete(recursive: true);
  });

  group('network playback', () {
    test(
      'missing Hongguo preview directs viewers back without opening media',
      () async {
        playback.dispose();
        var requests = 0;
        var decoders = 0;
        playback = Playback(
          library,
          catalog,
          hongguo: HongguoSource(
            fetch: (_) async {
              requests++;
              return '<html></html>';
            },
          ),
          networkFactory: (_) {
            decoders++;
            return queue.removeAt(0);
          },
        );
        final preview = Episode.online(
          id: 'hg-123-1',
          title: '第1集',
          remoteId: '123',
          sourceUrl: Uri.https('hongguoduanju.com', '/player/123'),
        );
        await playback.select(preview);
        expect(playback.error, contains('返回详情前往红果官网'));
        expect(requests, 1);
        expect(decoders, 0);
        expect(library.progress, isEmpty);
      },
    );

    final first = Episode.online(id: 'online-1', title: 'One', remoteId: 'one');
    final second = Episode.online(
      id: 'online-2',
      title: 'Two',
      remoteId: 'two',
    );
    final collection = Drama.online(
      id: 'online',
      title: '合集',
      summary: '在线短片',
      genre: '短片',
      pinyin: 'he ji',
      episodes: [first, second],
    );
    final file = Uri.https('example.org', '/one.mp4');
    final nextFile = Uri.https('example.org', '/two.mp4');
    late List<Uri> opened;

    void useSource(Future<Uri> Function(Episode) lookup) {
      playback.dispose();
      opened = [];
      playback = Playback(
        library,
        catalog,
        factory: (_) => queue.removeAt(0),
        source: _Source(lookup),
        networkFactory: (url) {
          opened.add(url);
          return queue.removeAt(0);
        },
      );
      playback.updateCatalog(catalog.mergeOnline([collection]));
    }

    test(
      'resolved URLs follow the active catalog and persist by episode ID',
      () async {
        useSource((e) async => e.id == first.id ? file : nextFile);
        final old = queue.first;
        await playback.select(first);
        await playback.seek(8);
        await playback.next();
        expect(old.closed, isTrue);
        expect(playback.episode, second);
        expect(playback.position, 0);
        await playback.select(first);
        expect(playback.position, 8);
        expect(opened, [file, nextFile, file]);
        expect(
          await File('${directory.path}/library.json').readAsString(),
          isNot(contains(file.host)),
        );
      },
    );

    test(
      'retry resolves again after lookup and native decoder failures',
      () async {
        var calls = 0;
        useSource((e) async {
          if (++calls == 1) throw const SocketException('offline');
          return calls == 2 ? file : nextFile;
        });
        await library.saveProgress(first.id, 9);
        await playback.select(first);
        expect(playback.phase, 'failed');
        expect(opened, isEmpty);
        expect(library.progress[first.id], 9);
        final old = queue.first;
        await playback.play();
        expect(playback.position, 9);
        old.value = VideoPlayerValue.erroneous('stream no longer available');
        expect(playback.phase, 'failed');
        await playback.play();
        expect(old.closed, isTrue);
        expect(opened, [file, nextFile]);
        expect(playback.phase, 'playing');
        expect(playback.position, 9);
      },
    );

    for (final staleError in [false, true]) {
      test('rapid online change, stale error = $staleError', () async {
        final pending = Completer<Uri>();
        final started = Completer<void>();
        useSource((e) {
          if (e == second) return Future.value(nextFile);
          started.complete();
          return pending.future;
        });
        final owner = await library.beginProgressSession(first.id);
        final selecting = playback.select(first);
        await started.future;
        await playback.select(second);
        if (staleError) {
          pending.completeError(const SocketException('offline'));
        } else {
          pending.complete(file);
        }
        await selecting;
        expect(opened, [nextFile]);
        expect(playback.episode, second);
        expect(playback.phase, 'playing');
        expect(
          await library.saveProgressForSession(first.id, 5, owner.revision),
          isTrue,
        );
      });
    }

    test(
      'a late address cannot replace a subsequent offline selection',
      () async {
        final pending = Completer<Uri>();
        final started = Completer<void>();
        useSource((e) {
          started.complete();
          return pending.future;
        });
        final selecting = playback.select(first);
        await started.future;
        expect(playback.phase, 'loading');
        await playback.select(episodes.first);
        pending.complete(file);
        await selecting;
        expect(opened, isEmpty);
        expect(playback.episode, episodes.first);
        expect(playback.phase, 'playing');
      },
    );

    test(
      'closing during lookup preserves the other window’s session',
      () async {
        final pending = Completer<Uri>();
        final started = Completer<void>();
        useSource((e) {
          started.complete();
          return pending.future;
        });
        final owner = await library.beginProgressSession(first.id);
        final selecting = playback.select(first);
        await started.future;
        await playback.close();
        pending.complete(file);
        await selecting;
        expect(opened, isEmpty);
        expect(playback.phase, 'idle');
        expect(
          await library.saveProgressForSession(first.id, 5, owner.revision),
          isTrue,
        );
      },
    );

    test('lookup timeout fails closed and ignores a late URL', () async {
      final pending = Completer<Uri>();
      useSource((e) => pending.future);
      final selecting = playback.select(first);
      expect(playback.loading, isTrue);
      await selecting.timeout(const Duration(seconds: 22));
      expect(playback.error, contains('超时'));
      pending.complete(file);
      await Future<void>.delayed(Duration.zero);
      expect(opened, isEmpty);
      expect(playback.phase, 'failed');
    });
  });

  test(
    'rapid consecutive changes wait for the first decoder to release',
    () async {
      final first = queue.first..disposing = Completer<void>();
      await playback.select(episodes.first);
      final switching = playback.next();
      await first.startedDisposal.future;
      final last = playback.next();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final count = queue.length;
      first.disposing!.complete();
      await Future.wait([switching, last]);
      expect(count, 2);
      expect(first.closed, isTrue);
      expect(playback.episode, episodes.last);
    },
  );
  test('a no-op second native dispose cannot unblock a decoder', () async {
    final controller = _OneShotController();
    var opened = 0;
    final player = Playback(
      library,
      Catalog.parse(File('assets/catalog.json').readAsStringSync()),
      factory: (_) =>
          ++opened == 1 ? videoBackendForTesting(controller) : _Player(),
    );
    addTearDown(player.dispose);
    await player.select(episodes.first);
    expect(player.phase, 'playing');
    await player.next();
    await player.play();
    await player.close();
    await player.select(episodes.last);
    expect(controller.disposalAttempts, 1);
    expect(opened, 1);
    expect(player.phase, 'failed');
    expect(player.error, contains('重启应用'));
  });
  test('failed dispose blocks a new decoder', () async {
    final first = queue.first..disposing = Completer<void>();
    await playback.select(episodes.first);
    final changing = playback.next();
    await first.startedDisposal.future;
    first.disposing!.completeError(StateError('busy'));
    await changing;
    expect(playback.phase, 'failed');
    expect(queue.length, 2);
  });
  test(
    'failed release retries the same decoder once across rapid requests',
    () async {
      final first = queue.first..disposing = Completer<void>();
      await playback.select(episodes.first);
      final change = playback.next();
      await first.startedDisposal.future;
      first.disposing!.completeError(StateError('busy'));
      await change;
      await playback.play();
      expect(playback.phase, 'failed');
      expect(first.disposalAttempts, 2);
      expect(queue.length, 2);
      first.disposing = Completer<void>();
      final retry = playback.play();
      final latest = playback.select(episodes.last);
      await Future<void>.delayed(Duration.zero);
      expect(first.disposalAttempts, 3);
      expect(queue.length, 2);
      first.disposing!.complete();
      await Future.wait([retry, latest]);
      expect(first.closed, isTrue);
      expect(playback.episode, episodes.last);
      expect(playback.phase, 'playing');
      expect(playback.error, isNull);
      expect(queue.length, 1);
    },
  );
  test('close followed by reopen waits for disposal', () async {
    final first = queue.first..disposing = Completer<void>();
    await playback.select(episodes.first);
    final closing = playback.close();
    await first.startedDisposal.future;
    final reopening = playback.select(episodes.last);
    expect(queue.length, 2);
    first.disposing!.complete();
    await Future.wait([closing, reopening]);
    expect(first.disposalAttempts, 1);
    expect(playback.phase, 'playing');
  });
  test('late native clock cannot undo resume or an explicit seek', () async {
    final episode = episodes.first;
    final backend = queue.first;
    await library.saveProgress(episode.id, 6);
    await playback.select(episode);
    backend.value = backend.value.copyWith(
      position: const Duration(milliseconds: 5999),
    );
    await playback.pause();
    expect(library.progress[episode.id], 6);
    await playback.seek(12);
    backend.value = backend.value.copyWith(
      position: const Duration(seconds: 5),
    );
    await playback.pause();
    expect(library.progress[episode.id], 12);
    await playback.seek(2);
    await playback.close();
    expect(library.progress[episode.id], 2);
  });
  test('active windows resume latest progress and ignore late saves', () async {
    final other = Library(File('${directory.path}/library.json'));
    addTearDown(other.dispose);
    final id = episodes.first.id;
    await library.load();
    await other.saveProgress(id, 12);
    await playback.select(episodes.first);
    expect(playback.position, 12);
    final session = await other.beginProgressSession(id);
    await other.saveProgressForSession(id, 8, session.revision);
    await playback.seek(20);
    expect(playback.saveError, contains('接管'));
    expect(playback.canRetrySave, isFalse);
    await playback.close();
    await playback.retrySaves();
    await playback.select(episodes.first);
    expect(playback.position, 8);
    expect(playback.saveError, isNull);
  });
  test(
    'retry after another session started never replaces its progress',
    () async {
      final l = _MemoryLibrary()..fail = true;
      addTearDown(l.dispose);
      final p = Playback(
        l,
        Catalog.parse(File('assets/catalog.json').readAsStringSync()),
        factory: (_) => _Player(),
      );
      addTearDown(p.dispose);
      final episode = episodes.first;
      await p.select(episode);
      await p.seek(3);
      await p.close();
      expect(p.canRetrySave, isTrue);
      l.fail = false;
      final owner = await l.beginProgressSession(episode.id);
      await l.saveProgressForSession(episode.id, 9, owner.revision);
      await p.retrySaves();
      expect(p.canRetrySave, isFalse);
      expect(l.positions[episode.id], 9);
      expect(p.saveError, contains('接管'));
    },
  );
  for (final suffix in ['lock', 'tmp']) {
    test(
      'blocked .$suffix allows isolated resume after storage recovers',
      () async {
        final file = File('${directory.path}/library.json');
        final other = Library(file);
        addTearDown(other.dispose);
        final episode = episodes.first;
        await library.loadOrQuarantine();
        await other.saveProgress(episode.id, 6);
        final original = await file.readAsString();
        if (suffix == 'lock') await File('${file.path}.lock').delete();
        final blocker = await Directory('${file.path}.$suffix').create();
        await playback.select(episode);
        expect(playback.playing, isTrue);
        expect(playback.temporaryNotice, contains('仅在本窗口有效'));
        expect(playback.temporaryNotice, isNot(contains(directory.path)));
        expect(playback.position, 6);
        await playback.seek(13);
        await playback.close();
        expect(playback.canRetrySave, isFalse);
        expect(await file.readAsString(), original);

        await blocker.delete();
        final session = await other.beginProgressSession(episode.id);
        await other.saveProgressForSession(episode.id, 9, session.revision);
        await playback.select(episodes.last);
        expect(playback.temporaryNotice, isNull);
        await playback.seek(4);
        await playback.select(episode);
        expect(playback.temporaryNotice, isNotNull);
        expect(playback.position, 13);
        await playback.seek(17);
        await playback.close();
        await playback.retrySaves();
        await other.load();
        expect(other.progress[episode.id], 9);
        expect(other.progress[episodes.last.id], 4);
        expect(
          await other.saveProgressForSession(episode.id, 10, session.revision),
          isTrue,
        );
      },
    );
  }

  test('reopening after failed save keeps disk retry and temporary positions distinct', () async {
    final l = _MemoryLibrary()..fail = true;
    addTearDown(l.dispose);
    final p = Playback(l, catalog, factory: (_) => _Player());
    addTearDown(p.dispose);
    final episode = episodes.first;
    await p.select(episode);
    await p.seek(3);
    await p.close();
    await p.select(episode);
    expect(p.playing, isTrue);
    expect(p.position, 3);
    expect(p.temporaryNotice, isNotNull);
    await p.seek(11);
    await p.close();
    expect(p.canRetrySave, isTrue);
    l.fail = false;
    await p.retrySaves();
    expect(l.positions[episode.id], 3);
    expect(l.revision, 1);
    await p.select(episode);
    expect(p.position, 11);
    await p.close();
    expect(l.positions[episode.id], 3);
  });

  test(
    'newer disk schema is preserved when a new session is requested',
    () async {
      await library.loadOrQuarantine();
      const newer = '{"version":99}';
      final file = await File('${directory.path}/library.json')
          .writeAsString(newer);
      await playback.select(episodes.first);
      expect(playback.error, contains('升级'));
      expect(await file.readAsString(), newer);
    },
  );

  test('save failure survives exit until retry', () async {
    final l = _MemoryLibrary()..fail = true;
    final a = _Player();
    final p = Playback(
      l,
      Catalog.parse(File('assets/catalog.json').readAsStringSync()),
      factory: (_) => a,
    );
    await p.select(episodes.first);
    await a.seekTo(const Duration(seconds: 3));
    await p.close();
    expect(p.saveError, isNotNull);
    l.fail = false;
    await p.retrySaves();
    expect(l.positions[episodes.first.id], 3);
    expect(p.saveError, isNull);
    p.dispose();
    l.dispose();
  });
  testWidgets('remote resume restarts control timeout', (t) async {
    final l = _MemoryLibrary();
    final cat = Catalog.parse(File('assets/catalog.json').readAsStringSync());
    final p = Playback(l, cat, factory: (_) => _Player());
    await t.pumpWidget(
      Theater(
        home: Lounge(catalog: cat, library: l, html: '', player: p),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('播放'));
    await t.pumpAndSettle();
    await p.pause();
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 7));
    await p.play();
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 7));
    expect(p.phase, 'playing');
    expect(find.text('暂停'), findsNothing);
  });
  test('auto next runs only once and respects cancellation', () async {
    final first = queue.first, second = queue[1];
    playback.autoNext = true;
    await playback.select(episodes.first);
    first.value = first.value.copyWith(isCompleted: true, isPlaying: false);
    await second.started.future.timeout(const Duration(seconds: 3));
    while (!playback.playing) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(playback.episode, episodes[1]);
    second.value = second.value.copyWith(isCompleted: true, isPlaying: false);
    playback.autoNext = false;
    await Future<void>.delayed(Duration.zero);
    expect(playback.episode, episodes[1]);
  });
  test('rate is applied to current and next episode', () async {
    final first = queue.first;
    final second = queue[1];
    await playback.select(episodes.first);
    await playback.changeSpeed(1.5);
    expect(first.rate, 1.5);
    await playback.next();
    expect(second.rate, 1.5);
    await playback.changeSpeed(-2);
    expect(playback.speed, 1.5);
  });
  test(
    'pause, switch, resume and close persist episode-specific progress',
    () async {
      final first = queue.first;
      await playback.select(episodes.first);
      expect(playback.playing, isTrue);
      expect(playback.duration, 30);
      expect(playback.surface, isA<Text>());
      await first.seekTo(const Duration(seconds: 4));
      await playback.pause();
      expect(playback.playing, isFalse);
      expect(library.progress[episodes.first.id], 4);
      await playback.play();
      expect(playback.playing, isTrue);
      await playback.next();
      expect(first.closed, isTrue);
      expect(playback.episode, episodes[1]);
      expect(playback.position, 0);
      await playback.seek(12);
      await playback.select(episodes.first);
      expect(playback.position, 4);
      expect(library.progress[episodes[1].id], 12);
      await playback.close();
      expect(playback.episode, isNull);
      expect(playback.playing, isFalse);
      expect(playback.position, 0);
    },
  );

  test(
    'slow initialisation and stale errors cannot override a later selection',
    () async {
      final slow = queue.first..waitFor = Completer<void>();
      slow.broken = true;
      final selecting = playback.select(episodes.first);
      await slow.started.future;
      expect(playback.loading, isTrue);
      final oldGeneration = playback.generation;
      await playback.select(episodes[1]);
      slow.waitFor!.complete();
      await selecting;
      expect(playback.generation, greaterThan(oldGeneration));
      expect(slow.closed, isTrue);
      expect(slow.plays, 0);
      expect(playback.episode, episodes[1]);
      expect(playback.playing, isTrue);
      expect(playback.error, isNull);
    },
  );

  test(
    'close cancels a pending load without dropping previous resume position',
    () async {
      await library.saveProgress(episodes.first.id, 9);
      final slow = queue.first..waitFor = Completer<void>();
      final selecting = playback.select(episodes.first);
      await slow.started.future;
      await playback.close();
      slow.waitFor!.complete();
      await selecting;
      expect(playback.episode, isNull);
      expect(playback.loading, isFalse);
      expect(library.progress[episodes.first.id], 9);
      expect(slow.closed, isTrue);
      expect(slow.plays, 0);
    },
  );

  test(
    'backgrounding during load suppresses autoplay and persists pause',
    () async {
      final first = queue.first..waitFor = Completer<void>();
      final selecting = playback.select(episodes.first);
      await first.started.future;
      playback.didChangeAppLifecycleState(AppLifecycleState.paused);
      first.waitFor!.complete();
      await selecting;
      expect(playback.playing, isFalse);
      await playback.play();
      expect(playback.playing, isFalse);
      playback.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(playback.playing, isFalse);
      await playback.play();
      await first.seekTo(const Duration(seconds: 2));
      playback.didChangeAppLifecycleState(AppLifecycleState.hidden);
      expect(playback.playing, isFalse);
      await playback.close();
      expect(library.progress[episodes.first.id], 2);
    },
  );

  test('seek is clamped and completion resets progress, next stops at show boundary', () async {
    final player = queue.first;
    await playback.select(episodes.last);
    await playback.seek(-9);
    expect(playback.position, 0);
    await playback.seek(190);
    expect(playback.position, 30);
    player.value = player.value.copyWith(isCompleted: true, isPlaying: false);
    final before = playback.generation;
    await playback.next();
    expect(playback.generation, before);
    await playback.play();
    expect(playback.position, 0);
    expect(playback.playing, isTrue);
    await playback.close();
    expect(library.progress[episodes.last.id], 0);
  });

  test(
    'initialization error and native playback error both allow explicit retry',
    () async {
      queue.first.broken = true;
      final second = queue[1];
      await playback.select(episodes.first);
      expect(playback.error, isNotEmpty);
      expect(playback.playing, isFalse);
      expect(playback.loading, isFalse);
      await playback.play();
      expect(playback.error, isNull);
      expect(playback.playing, isTrue);
      second.value = VideoPlayerValue.erroneous('decoder failure');
      expect(playback.error, isNotEmpty);
      expect(playback.playing, isFalse);
      await playback.play();
      expect(second.closed, isTrue);
      expect(playback.playing, isTrue);
      expect(playback.error, isNull);
    },
  );
}
