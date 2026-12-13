import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'package:xingyu/catalog.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/main.dart';

class _Player extends ValueNotifier<VideoPlayerValue>
    implements PlaybackBackend {
  _Player() : super(const VideoPlayerValue(duration: Duration(seconds: 30)));

  final started = Completer<void>();
  Completer<void>? waitFor;
  Completer<void>? disposing;
  final startedDisposal = Completer<void>();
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
    startedDisposal.complete();
    if (disposing != null) await disposing!.future;
    closed = true;
    super.dispose();
  }
}

class _MemoryLibrary extends Library {
  _MemoryLibrary() : super(File('unused.json'));
  bool fail = false;
  final positions = <String, int>{};
  @override
  Future<void> saveProgress(String id, int seconds) async {
    if (fail) throw const FileSystemException('write failed');
    positions[id] = seconds;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Playback playback;
  late Library library;
  late Directory directory;
  late List<Episode> episodes;
  late List<_Player> queue;

  setUp(() {
    final catalog = Catalog.parse(
      File('assets/catalog.json').readAsStringSync(),
    );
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
