import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Slider;
import 'package:video_player/video_player.dart';

import 'package:xingyu/catalog.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/media.dart';
import 'package:xingyu/media_proxy.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/proxy_settings.dart';
import 'package:xingyu/system_media_session.dart';

class _Source implements OnlineSource {
  _Source(this.lookup);
  final Future<Uri> Function(Episode) lookup;
  @override
  Future<Uri> resolve(Episode episode) => lookup(episode);
  @override
  Future<List<Drama>> load() => throw UnimplementedError();
}

class _DelayedRelay extends MediaProxyServer {
  _DelayedRelay() : super(const ProxySettings());

  final opening = Completer<void>();
  final pending = Completer<MediaProxyRoute>();

  @override
  Future<MediaProxyRoute> open(Uri url, Map<String, String> headers) {
    opening.complete();
    return pending.future;
  }
}

class _Route implements MediaProxyRoute {
  @override
  final uri = Uri.http('127.0.0.1', '/fixture');
  @override
  MediaReadFailure? readFailure;
  int closes = 0;
  @override
  Future<void> close() async {
    closes++;
  }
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
  bool failPlay = false;
  bool failSeek = false;
  Completer<void>? seeking;
  int plays = 0;
  int pauses = 0;
  Completer<void>? pausing;
  int seeks = 0;
  double rate = 1;
  bool rejectSpeed = false;
  Completer<void>? settingSpeed;
  @override
  Future<void> setSpeed(double speed) async {
    // Match video_player: update the cached rate first and defer application
    // while paused. A rejected value stays cached until explicitly replaced.
    value = value.copyWith(playbackSpeed: speed);
    if (value.isPlaying) await _applyRate(speed);
  }

  Future<void> _applyRate(double speed) async {
    if (rejectSpeed) throw UnsupportedError('speed');
    if (settingSpeed != null) await settingSpeed!.future;
    if (!closed) rate = speed;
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
    if (failPlay) throw StateError('native playback did not start');
    value = value.copyWith(isPlaying: true);
    if (value.playbackSpeed != rate) await _applyRate(value.playbackSpeed);
  }

  @override
  Future<void> pause() async {
    pauses++;
    if (pausing != null) await pausing!.future;
    if (!closed) value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks++;
    if (seeking != null) await seeking!.future;
    if (failSeek) throw StateError('seek https://private.test/?token=secret');
    value = value.copyWith(position: position, isCompleted: false);
  }

  void repeatClock() => notifyListeners();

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

class _EvidencePlayer extends _Player {
  int reads = 0;
  bool unreadable = false;
  bool pauseFailsUnreadably = false;
  VideoPlayerValue? silentValue;
  final retiredListeners = <VoidCallback>[];

  @override
  VideoPlayerValue get value {
    reads++;
    if (unreadable) throw StateError('private native value failure');
    return silentValue ?? super.value;
  }

  @override
  set value(VideoPlayerValue next) {
    silentValue = null;
    super.value = next;
  }

  @override
  void removeListener(VoidCallback listener) {
    retiredListeners.add(listener);
    super.removeListener(listener);
  }

  @override
  Future<void> pause() async {
    if (pauseFailsUnreadably) {
      unreadable = true;
      throw StateError('private native pause failure');
    }
    await super.pause();
  }
}

class _MemoryLibrary extends Library {
  _MemoryLibrary() : super(File('unused.json'));
  bool fail = false;
  final positions = <String, int>{};
  Completer<void>? starting;
  Completer<void>? writing;
  final writes = <int>[];
  final orderModes = <bool>[];
  @override
  Future<ProgressSession> beginProgressSession(
    String id, {
    bool Function()? isCurrent,
    bool resetProgress = false,
  }) async {
    if (starting != null) await starting!.future;
    if (isCurrent?.call() == false) throw const ProgressSessionCancelled();
    if (resetProgress) positions.remove(id);
    return ProgressSession(revision: ++revision, seconds: positions[id] ?? 0);
  }

  int revision = 0;
  @override
  Future<bool> saveProgressForSession(
    String id,
    int seconds,
    int owner, {
    bool preserveOrder = false,
  }) async {
    writes.add(seconds);
    orderModes.add(preserveOrder);
    if (writing != null) await writing!.future;
    if (fail) throw const FileSystemException('write failed');
    if (owner != revision) return false;
    positions[id] = seconds;
    return true;
  }
}

class _RouteResolver implements MediaResolver {
  bool failBackup = false;
  int calls = 0;

  @override
  Future<MediaPlan> resolve(
    EpisodeLike episode, {
    String? lineId,
    int? quality,
  }) async {
    calls++;
    if (lineId == 'backup' && failBackup) {
      throw const MediaResolutionFailure('备用线路不可用');
    }
    return MediaPlan(
      episodeId: episode.id,
      url: Uri.parse(
        lineId == 'backup'
            ? 'https://example.test/backup.mp4'
            : 'https://example.test/main.mp4',
      ),
      lineId: lineId ?? 'main',
    );
  }
}

class _FakePlaybackMediaSession implements PlaybackMediaSession {
  PlaybackCommandHandler? onCommand;
  bool active = false;
  int deactivations = 0;
  final snapshots = <SystemMediaSnapshot>[];

  @override
  bool get supportsBackgroundAudio => true;

  @override
  Future<void> activate(PlaybackCommandHandler handler) async {
    onCommand = handler;
    active = true;
  }

  @override
  Future<void> update(SystemMediaSnapshot snapshot) async {
    snapshots.add(snapshot);
  }

  @override
  Future<void> deactivate() async {
    deactivations++;
    active = false;
    onCommand = null;
  }

  Future<void> dispatch(PlaybackCommand command, {Duration? position}) async {
    final handler = onCommand;
    if (handler == null) throw StateError('media session is not active');
    await handler(command, position: position);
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
    await library.flush();
    library.dispose();
    await directory.delete(recursive: true);
  });

  group('V5 clock recovery', () {
    late Playback playback;
    late _MemoryLibrary library;

    void clockTest(String name, Future<void> Function(WidgetTester) body) {
      testWidgets(name, (tester) async {
        try {
          await body(tester);
        } finally {
          await playback.close();
          playback.dispose();
          library.dispose();
        }
      });
    }

    _MemoryLibrary clocked(WidgetTester tester) {
      final memory = _MemoryLibrary();
      library = memory;
      final start = tester.binding.clock.now();
      playback = Playback(
        library,
        catalog,
        elapsed: () => tester.binding.clock.now().difference(start),
        factory: (_) => queue.removeAt(0),
        systemMediaSession: _FakePlaybackMediaSession(),
      );
      return memory;
    }

    for (final mode in ['silent', 'repeated', 'buffering']) {
      clockTest('fails a $mode stalled clock without a native error', (
        t,
      ) async {
        final memory = clocked(t);
        final backend = queue.first;
        await playback.select(episodes.first);
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 6),
        );
        await t.pump();
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 8),
          isBuffering: mode == 'buffering',
        );
        for (var i = 0; i < 25; i++) {
          await t.pump(const Duration(seconds: 1));
          if (mode == 'repeated' && !backend.closed) backend.repeatClock();
          if (i == 3) expect(playback.waitingNotice, isNull);
          if (i == 4) {
            expect(playback.waitingNotice, isNotNull);
            expect(playback.error, isNull);
            expect(queue.length, 2);
          }
        }
        expect(playback.error, isNotNull);
        expect(playback.phase, 'failed');
        expect(playback.waitingNotice, isNull);
        expect(playback.lastFailureSummary, contains('播放停滞'));
        final evidence = playback.playbackEvidence.firstFailure!;
        expect(evidence.attempt.outcome, PlaybackAttemptOutcome.failed);
        expect(evidence.attempt.stage, PlaybackStage.stall);
        expect(
          evidence.samples.any(
            (sample) => sample.trigger == PlaybackEvidenceTrigger.watchdog,
          ),
          isTrue,
        );
        expect(evidence.samples.last.snapshot.positionMs, 8000);
        expect(
          evidence.samples.last.snapshot.clock,
          PlaybackEvidenceClock.injected,
        );
        expect(memory.positions[episodes.first.id], 8);
        expect(backend.disposalAttempts, 1);
        expect(queue.length, 2);
        final resumed = queue.first;
        await playback.play();
        expect(playback.episode?.id, episodes.first.id);
        expect(playback.position, 8);
        expect(playback.error, isNull);
        await t.pump(const Duration(seconds: 1));
        resumed.value = resumed.value.copyWith(
          position: const Duration(seconds: 9),
        );
        await playback.pause();
        expect(memory.positions[episodes.first.id], 9);
      });
    }

    clockTest('a failed pending seek preserves the prior checkpoint', (
      t,
    ) async {
      final memory = clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 6),
      );
      await t.pump();
      backend.seeking = Completer<void>();
      final seeking = playback.seek(20);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 21),
      );
      await t.pump();
      backend.failSeek = true;
      backend.seeking!.complete();
      await seeking;
      expect(playback.phase, 'failed');
      expect(memory.positions[episodes.first.id], 6);
      await playback.play();
      expect(playback.position, 6);
    });

    clockTest('closing a pending seek cannot save its unconfirmed target', (
      t,
    ) async {
      final memory = clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 6),
      );
      await t.pump();
      backend.seeking = Completer<void>();
      final seeking = playback.seek(20);
      await playback.close();
      expect(memory.positions[episodes.first.id], 6);
      backend.failSeek = true;
      backend.seeking!.complete();
      await seeking;
      expect(playback.phase, 'idle');
      await t.pump(const Duration(seconds: 30));
      expect(playback.error, isNull);
      expect(playback.waitingNotice, isNull);
    });

    clockTest('short buffering recovers only after another clock sample', (
      t,
    ) async {
      clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 6),
      );
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 7),
        isBuffering: true,
      );
      await t.pump(const Duration(seconds: 8));
      expect(playback.waitingNotice, isNotNull);
      backend.value = backend.value.copyWith(isBuffering: false);
      expect(playback.waitingNotice, isNotNull);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 8),
      );
      expect(playback.waitingNotice, isNull);
      expect(playback.error, isNull);
      expect(queue.length, 2);
      await t.pump(const Duration(seconds: 4));
      expect(playback.waitingNotice, isNull);
    });

    clockTest('pause and hidden playback restart the foreground observation', (
      t,
    ) async {
      clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 6),
      );
      await t.pump(const Duration(seconds: 5));
      expect(playback.waitingNotice, isNotNull);
      await playback.pause();
      expect(playback.waitingNotice, isNull);
      await t.pump(const Duration(seconds: 40));
      expect(playback.error, isNull);
      await playback.play();
      await t.pump(const Duration(seconds: 4));
      expect(playback.waitingNotice, isNull);
      playback.didChangeAppLifecycleState(AppLifecycleState.hidden);
      expect(playback.playing, isTrue);
      await t.pump(const Duration(seconds: 40));
      expect(playback.error, isNull);
      expect(playback.waitingNotice, isNull);
      playback.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump(const Duration(seconds: 4));
      expect(playback.waitingNotice, isNull);
      await t.pump(const Duration(seconds: 1));
      expect(playback.waitingNotice, isNotNull);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 7),
      );
      expect(playback.waitingNotice, isNull);
    });

    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      clockTest(
        'a player created during $state waits for foreground observation',
        (t) async {
          final previous =
              t.binding.lifecycleState ?? AppLifecycleState.resumed;
          t.binding.handleAppLifecycleStateChanged(state);
          try {
            clocked(t);
            final backend = queue.first;
            await playback.select(episodes.first);
            backend.value = backend.value.copyWith(
              position: const Duration(seconds: 6),
            );
            await t.pump(const Duration(seconds: 30));
            expect(playback.error, isNull);
            expect(playback.waitingNotice, isNull);
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            await t.pump(const Duration(seconds: 4));
            expect(playback.waitingNotice, isNull);
            await t.pump(const Duration(seconds: 1));
            expect(playback.waitingNotice, isNotNull);
          } finally {
            t.binding.handleAppLifecycleStateChanged(previous);
          }
        },
      );
    }

    for (final command in [
      PlaybackCommand.play,
      PlaybackCommand.next,
      PlaybackCommand.previous,
    ]) {
      clockTest('background system $command keeps foreground observation off', (
        t,
      ) async {
        clocked(t);
        final backend = queue.first;
        await playback.select(
          command == PlaybackCommand.previous ? episodes[1] : episodes.first,
        );
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 6),
        );
        await t.pump();
        playback.didChangeAppLifecycleState(AppLifecycleState.hidden);
        if (command == PlaybackCommand.play) {
          await playback.pause();
        }
        await playback.handleSystemCommand(command);
        expect(playback.playing, isTrue);
        await t.pump(const Duration(seconds: 30));
        expect(playback.error, isNull);
        expect(playback.waitingNotice, isNull);
        playback.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await t.pump(const Duration(seconds: 4));
        expect(playback.waitingNotice, isNull);
        await t.pump(const Duration(seconds: 1));
        expect(playback.waitingNotice, isNotNull);
      });
    }

    clockTest('seek and a new generation get a fresh clock deadline', (
      t,
    ) async {
      clocked(t);
      final first = queue.first;
      await playback.select(episodes.first);
      first.value = first.value.copyWith(position: const Duration(seconds: 6));
      await t.pump(const Duration(seconds: 24));
      await playback.seek(8);
      expect(playback.waitingNotice, isNull);
      await t.pump(const Duration(seconds: 4));
      expect(playback.error, isNull);
      expect(playback.waitingNotice, isNull);
      await t.pump(const Duration(seconds: 20));
      await playback.select(episodes[1]);
      await t.pump(const Duration(seconds: 4));
      expect(playback.episode?.id, episodes[1].id);
      expect(playback.error, isNull);
      expect(playback.waitingNotice, isNull);
      expect(first.disposalAttempts, 1);
      await playback.close();
      await t.pump(const Duration(seconds: 30));
      expect(playback.phase, 'idle');
      expect(playback.lastFailureSummary, isNull);
    });

    clockTest('initialization and completion are outside the clock deadline', (
      t,
    ) async {
      final memory = clocked(t);
      final backend = queue.first..waitFor = Completer<void>();
      final selecting = playback.select(episodes.first);
      await t.pump();
      await t.pump(const Duration(seconds: 14));
      expect(playback.loading, isTrue);
      expect(playback.waitingNotice, isNull);
      expect(playback.error, isNull);
      backend.waitFor!.complete();
      await selecting;
      await t.pump(const Duration(seconds: 4));
      expect(playback.waitingNotice, isNull);
      backend.value = backend.value.copyWith(
        position: backend.value.duration,
        isCompleted: true,
        isPlaying: false,
      );
      await t.pump(const Duration(seconds: 30));
      expect(playback.error, isNull);
      expect(playback.waitingNotice, isNull);
      expect(memory.positions[episodes.first.id], 0);
    });

    clockTest('a silent native stop cannot bypass the clock deadline', (
      t,
    ) async {
      final memory = clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 6),
      );
      await t.pump();
      backend.value = backend.value.copyWith(isPlaying: false);
      await t.pump(const Duration(seconds: 25));
      expect(playback.phase, 'failed');
      expect(memory.positions[episodes.first.id], 6);
      expect(backend.disposalAttempts, 1);
    });

    clockTest('offline stall retry reopens only its original file', (t) async {
      final memory = clocked(t);
      playback.dispose();
      final file = File('${directory.path}/offline.mp4')
        ..writeAsBytesSync([1, 2, 3]);
      var networkRequests = 0;
      final resolver = _RouteResolver();
      final openedFiles = <String>[];
      final start = t.binding.clock.now();
      playback = Playback(
        library,
        catalog,
        elapsed: () => t.binding.clock.now().difference(start),
        resolver: resolver,
        networkFactory: (_) {
          networkRequests++;
          return _Player();
        },
        fileFactory: (value) {
          openedFiles.add(value.path);
          return queue.removeAt(0);
        },
        systemMediaSession: _FakePlaybackMediaSession(),
      );
      final episode = Episode.online(
        id: 'offline-stall',
        title: 'Downloaded',
        remoteId: 'test',
      );
      final first = queue.first;
      await t.runAsync(() => playback.select(episode, offlineFile: file));
      playback.didChangeAppLifecycleState(AppLifecycleState.resumed);
      first.value = first.value.copyWith(position: const Duration(seconds: 6));
      await t.pump(const Duration(seconds: 25));
      expect(playback.phase, 'failed');
      expect(playback.error, contains('下载文件'));
      expect(memory.positions[episode.id], 6);
      await t.runAsync(playback.play);
      playback.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(playback.isOfflineFile, isTrue);
      expect(playback.position, 6);
      expect(openedFiles, [file.path, file.path]);
      expect(networkRequests, 0);
      expect(resolver.calls, 0);
      expect(playback.lastFailureSummary, contains('下载文件 · 播放停滞'));
    });

    clockTest(
      'a timed out seek ignores its eventual reply and retires the timer',
      (t) async {
        final memory = clocked(t);
        final backend = queue.first;
        await playback.select(episodes.first);
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 6),
        );
        await t.pump();
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 8),
        );
        backend.seeking = Completer<void>();
        final seeking = playback.seek(20);
        await t.pump(const Duration(seconds: 16));
        await seeking;
        expect(playback.phase, 'failed');
        expect(playback.lastFailureSummary, contains('跳转位置 · 超时'));
        expect(memory.positions[episodes.first.id], 8);
        backend.failSeek = true;
        backend.seeking!.complete();
        await t.pump(const Duration(seconds: 30));
        expect(playback.waitingNotice, isNull);
        expect(memory.positions[episodes.first.id], 8);
        await playback.play();
        expect(playback.position, 8);
      },
    );

    clockTest('an obsolete seek timeout leaves the newer seek active', (
      t,
    ) async {
      final memory = clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 6),
      );
      await t.pump();
      final gate = Completer<void>();
      backend.seeking = gate;
      final older = playback.seek(20);
      backend.seeking = null;
      await playback.seek(12);
      expect(memory.positions[episodes.first.id], 12);
      await t.pump(const Duration(seconds: 16));
      await older;
      expect(playback.phase, 'playing');
      expect(playback.error, isNull);
      expect(backend.disposalAttempts, 0);
      gate.completeError(StateError('obsolete seek'));
      await t.pump();
      expect(playback.lastFailureSummary, isNull);
      expect(memory.positions[episodes.first.id], 12);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 13),
      );
      await playback.pause();
      expect(memory.positions[episodes.first.id], 13);
    });

    clockTest('waiting for speed confirmation still has a bounded clock wait', (
      t,
    ) async {
      clocked(t);
      final backend = queue.first;
      await playback.select(episodes.first);
      backend.settingSpeed = Completer<void>();
      final changing = playback.changeSpeed(1.5);
      await playback.pause();
      await playback.play();
      await t.pump(const Duration(seconds: 16));
      await changing;
      expect(playback.error, isNull);
      await t.pump(const Duration(seconds: 9));
      expect(playback.phase, 'failed');
      backend.settingSpeed!.complete();
      await t.pump();
      expect(playback.phase, 'failed');
      expect(backend.disposalAttempts, 1);
    });

    for (final failure in [
      null,
      MediaReadFailure.timeout,
      MediaReadFailure.interrupted,
    ]) {
      clockTest('a stalled decoder uses current relay evidence $failure', (
        t,
      ) async {
        clocked(t);
        playback.dispose();
        final route = _Route();
        final relay = _DelayedRelay()..pending.complete(route);
        final start = t.binding.clock.now();
        playback = Playback(
          library,
          catalog,
          mediaProxy: relay,
          elapsed: () => t.binding.clock.now().difference(start),
          networkFactory: (_) => queue.removeAt(0),
          systemMediaSession: _FakePlaybackMediaSession(),
        );
        final episode = Episode.online(
          id: 'test-private-id',
          title: 'Private title',
          remoteId: 'test',
        );
        final backend = queue.first;
        await playback.select(
          episode,
          plan: MediaPlan(
            episodeId: episode.id,
            url: Uri.parse('https://private.test/?token=secret'),
          ),
        );
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 6),
        );
        route.readFailure = failure;
        await t.pump(const Duration(seconds: 25));
        expect(playback.phase, 'failed');
        final summary = playback.lastFailureSummary!;
        expect(summary, contains(failure == null ? '播放停滞' : '代理读流'));
        if (failure == MediaReadFailure.timeout) {
          expect(summary, contains('超时'));
        }
        if (failure == MediaReadFailure.interrupted) {
          expect(summary, contains('连接异常'));
        }
        expect(summary, isNot(contains('private')));
        expect(summary, isNot(contains('Private')));
        expect(summary, isNot(contains('secret')));
        expect(route.closes, 1);
        expect(backend.disposalAttempts, 1);
      });
    }
  });

  group('network playback', () {
    test('reuses a verified media plan only for its episode', () async {
      playback.dispose();
      final resolver = _RouteResolver();
      final first = Episode.online(
        id: 'plan-1',
        title: '计划一',
        remoteId: 'plan-1',
        sourceId: 'fixture',
      );
      final second = Episode.online(
        id: 'plan-2',
        title: '计划二',
        remoteId: 'plan-2',
        sourceId: 'fixture',
      );
      final backends = [_Player(), _Player(), _Player()];
      final opened = <Uri>[];
      playback = Playback(
        library,
        catalog,
        resolver: resolver,
        networkFactory: (url) {
          opened.add(url);
          return backends.removeAt(0);
        },
      );
      final verified = MediaPlan(
        episodeId: first.id,
        url: Uri.parse('https://example.test/verified.mp4'),
      );
      await playback.select(first, plan: verified);
      expect(resolver.calls, 0);
      expect(opened.single, verified.url);

      await playback.select(second, plan: verified);
      expect(resolver.calls, 1);
      expect(opened.last, Uri.parse('https://example.test/main.mp4'));
    });

    test('a late line failure leaves a newer line request alone', () async {
      playback.dispose();
      final first = _Player();
      final stale = _Player()
        ..waitFor = Completer<void>()
        ..broken = true;
      final newer = _Player()..waitFor = Completer<void>();
      final backends = [first, stale, newer];
      final resolver = _RouteResolver();
      final route = Episode.online(
        id: 'route-1',
        title: '线路测试',
        remoteId: 'route',
        sourceId: 'fixture',
      );
      playback = Playback(
        library,
        catalog,
        resolver: resolver,
        networkFactory: (_) => backends.removeAt(0),
      );
      await playback.select(route);
      final changing = playback.selectLine('backup');
      await stale.started.future;
      final latest = playback.selectLine('other');
      await newer.started.future;
      stale.waitFor!.complete();
      await changing;
      expect(playback.lineError, isNull);
      expect(stale.disposalAttempts, 1);
      newer.waitFor!.complete();
      await latest;
      expect(first.closed, isTrue);
      expect(playback.selectedLineId, 'other');
      expect(playback.playing, isTrue);
    });

    test('failed line switch keeps current decoder and successful switch replaces it', () async {
      playback.dispose();
      final first = _Player();
      final second = _Player();
      final backends = [first, second];
      final resolver = _RouteResolver();
      final episode = Episode.online(
        id: 'route-1',
        title: '线路测试',
        remoteId: 'route',
        sourceId: 'fixture',
      );
      playback = Playback(
        library,
        catalog,
        resolver: resolver,
        networkFactory: (_) => backends.removeAt(0),
      );
      await playback.select(episode);
      expect(first.value.isPlaying, isTrue);

      resolver.failBackup = true;
      await playback.selectLine('backup');
      expect(first.closed, isFalse);
      expect(playback.episode?.id, episode.id);
      expect(playback.lineError, contains('备用线路不可用'));

      resolver.failBackup = false;
      await playback.selectLine('backup');
      expect(first.closed, isTrue);
      expect(playback.selectedLineId, 'backup');
      expect(playback.playing, isTrue);
    });

    test('malformed Hongguo preview fails without opening media', () async {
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
      expect(playback.lookupError, isA<HongguoStructureError>());
      expect(hongguoUnavailable(playback.lookupError!), isTrue);
      expect(requests, 1);
      expect(decoders, 0);
      expect(library.progress, isEmpty);
    });

    test('a native failure after retry clears the old lookup error', () async {
      playback.dispose();
      final preview = Episode.online(
        id: 'hg-123-1',
        title: '第1集',
        originalTitle: '星河 第1集',
        remoteId: '123',
        sourceUrl: Uri.https('hongguoduanju.com', '/player/123'),
      );
      var attempts = 0;
      queue.first.broken = true;
      playback = Playback(
        library,
        catalog,
        hongguo: HongguoSource(
          fetch: (_) async {
            if (++attempts == 1) throw const HongguoNoPreview();
            return '''
<script type="application/ld+json">{
  "@type":"VideoObject", "name":"星河 第1集",
  "url":"https://hongguoduanju.com/player/123/v1_abc",
  "about":{"@type":"TVEpisode","@id":"https://hongguoduanju.com/player/123/v1_abc#episode"},
  "contentUrl":"https://hongguoduanju.com/video/public/v1_abc/360p.mp4"
}</script>''';
          },
        ),
        networkFactory: (_) => queue.removeAt(0),
      );
      await playback.select(preview);
      expect(playback.lookupError, isA<HongguoNoPreview>());
      expect(playback.error, contains('暂不可用'));
      expect(playback.lastFailureSummary, contains('红果首集 · 解析地址 · 无公开试看'));
      await playback.play();
      expect(playback.lookupError, isNull);
      expect(playback.error, contains('无法播放'));
      final summary = playback.lastFailureSummary;
      expect(summary, contains('红果首集 · 初始化 · 原因未知'));
      expect(summary, isNot(contains('星河')));
      expect(summary, isNot(contains(preview.id)));
      await playback.play();
      expect(playback.playing, isTrue);
      expect(playback.error, isNull);
      expect(playback.lastFailureSummary, summary);
      expect(attempts, 3);
      await playback.seek(7);
      await playback.close();
      await playback.select(preview);
      expect(playback.position, 7);
      expect(attempts, 4);
    });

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

    void useSource(
      Future<Uri> Function(Episode) lookup, {
      bool? preloadNetworkDecoder,
    }) {
      playback.dispose();
      opened = [];
      playback = Playback(
        library,
        catalog,
        factory: (_) => queue.removeAt(0),
        fileFactory: (_) => queue.removeAt(0),
        source: _Source(lookup),
        preloadNetworkDecoder: preloadNetworkDecoder,
        networkFactory: (url) {
          opened.add(url);
          return queue.removeAt(0);
        },
      );
      playback.updateCatalog(catalog.mergeOnline([collection]));
    }

    test(
      'a failed relay read alone never interrupts a healthy decoder',
      () async {
        playback.dispose();
        final relay = _DelayedRelay();
        final route = _Route();
        final backend = queue.first;
        playback = Playback(
          library,
          catalog,
          mediaProxy: relay,
          resolver: _RouteResolver(),
          networkFactory: (_) => backend,
        );
        final opening = playback.select(first);
        await relay.opening.future;
        relay.pending.complete(route);
        await opening;
        route.readFailure = MediaReadFailure.timeout;
        expect(playback.playing, isTrue);
        expect(playback.lastFailureSummary, isNull);
        backend.value = VideoPlayerValue.erroneous('private decoder details');
        expect(playback.lastFailureSummary, contains('代理读流 · 超时'));
        expect(playback.error, contains('代理读流超时'));
        await playback.close();
        expect(route.closes, 1);
      },
    );

    test('reports relay startup only for the current selection', () async {
      for (final cancelled in [false, true]) {
        playback.dispose();
        final relay = _DelayedRelay();
        playback = Playback(
          library,
          catalog,
          resolver: _RouteResolver(),
          mediaProxy: relay,
          networkFactory: (_) => throw StateError('unexpected decoder'),
        );
        expect(playback.lastFailureSummary, isNull);
        final opening = playback.select(first);
        await relay.opening.future;
        if (cancelled) await playback.close();
        relay.pending.completeError(const SocketException('127.0.0.1:12345'));
        await opening;
        if (cancelled) {
          expect(playback.error, isNull);
          expect(playback.lastFailureSummary, isNull);
        } else {
          expect(playback.error, contains('代理启动'));
          expect(playback.lastFailureSummary, contains('代理启动 · 连接异常'));
          expect(playback.lastFailureSummary, isNot(contains('127.0.0.1')));
        }
      }
    });

    test(
      'failed resume retries the same episode and advances from 11 to 16',
      () async {
        final requests = <Episode>[];
        useSource((episode) async {
          requests.add(episode);
          return requests.length == 1 ? file : nextFile;
        });
        await library.saveProgress(first.id, 11);
        queue.first.failSeek = true;
        final retry = queue[1];
        await playback.select(first);
        expect(playback.error, contains('恢复位置'));
        expect(playback.lastFailureSummary, contains('恢复位置 · 原因未知'));
        expect(playback.lastFailureSummary, contains('续播 · 时钟未前进'));
        expect(playback.lastFailureSummary, isNot(contains('secret')));
        expect(library.progress[first.id], 11);
        await playback.play();
        expect(requests, [first, first]);
        expect(opened, [file, nextFile]);
        expect(playback.position, 11);
        retry.value = retry.value.copyWith(
          position: const Duration(seconds: 16),
        );
        await playback.close();
        final reopened = Library(File('${directory.path}/library.json'));
        addTearDown(reopened.dispose);
        await reopened.load();
        expect(reopened.progress[first.id], 16);
        expect(playback.lastFailureSummary, contains('恢复位置'));
        expect(
          await File('${directory.path}/library.json').readAsString(),
          isNot(contains('恢复位置')),
        );
      },
    );

    test(
      'system previous finds a later collection and stops at its start',
      () async {
        useSource((e) async => e == first ? file : nextFile);
        await playback.select(second);
        await playback.handleSystemCommand(PlaybackCommand.previous);
        expect(playback.episode, first);
        await playback.handleSystemCommand(PlaybackCommand.previous);
        expect(playback.episode, first);
        expect(opened, [nextFile, file]);
      },
    );

    test('a refreshed episode cannot reuse an old prepared decoder', () async {
      useSource(
        (e) async => e == second ? nextFile : file,
        preloadNetworkDecoder: true,
      );
      final stale = queue[1];
      await playback.select(episodes.first);
      await playback.preload(second);
      expect(stale.value.isInitialized, isTrue);
      final refreshed = Episode.online(
        id: second.id,
        title: 'Replacement',
        remoteId: 'new',
      );
      await playback.select(refreshed);
      expect(stale.closed, isTrue);
      expect(stale.plays, 0);
      expect(opened, [nextFile, file]);
      expect(playback.phase, 'playing');
    });

    test(
      'plan-only preload opens once after release and resolves afresh on retry',
      () async {
        var calls = 0;
        useSource((e) async {
          if (e == first) return file;
          return ++calls == 1 ? nextFile : file;
        }, preloadNetworkDecoder: false);
        final active = queue.first..disposing = Completer<void>();
        queue[1].broken = true;
        await playback.select(first);
        await playback.preload(second);
        await playback.preload(second);
        expect(calls, 1);
        expect(opened, [file]);
        expect(playback.preloading, isFalse);
        final switching = playback.next();
        await active.startedDisposal.future;
        expect(opened, [file]);
        active.disposing!.complete();
        await switching;
        expect(playback.phase, 'failed');
        expect(opened, [file, nextFile]);
        expect(calls, 1);
        await playback.play();
        expect(calls, 2);
        expect(opened, [file, nextFile, file]);
        expect(playback.phase, 'playing');
      },
    );

    test(
      'line switches still validate the decoder and invalidate the next plan',
      () async {
        playback.dispose();
        final resolver = _RouteResolver();
        playback = Playback(
          library,
          catalog.mergeOnline([collection]),
          resolver: resolver,
          preloadNetworkDecoder: false,
          networkFactory: (_) => queue.removeAt(0),
        );
        await playback.select(first);
        await playback.preload(second);
        final backup = queue.first..waitFor = Completer<void>();
        final changing = playback.selectLine('backup');
        await backup.started.future;
        expect(playback.playing, isTrue);
        expect(playback.selectedLineId, 'default');
        backup.waitFor!.complete();
        await changing;
        expect(playback.selectedLineId, 'backup');
        expect(backup.plays, 1);
        await playback.next();
        expect(resolver.calls, 4);
        expect(playback.episode, second);
        expect(playback.phase, 'playing');
      },
    );

    for (final reason in ['close', 'refresh', 'offline']) {
      test('plan-only preload is retired after $reason', () async {
        var calls = 0;
        useSource(
          (e) async => ++calls == 1 ? nextFile : file,
          preloadNetworkDecoder: false,
        );
        await playback.select(episodes.first);
        await playback.preload(second);
        expect(opened, isEmpty);
        var target = second;
        if (reason == 'close') {
          await playback.close();
        } else if (reason == 'refresh') {
          target = Episode.online(
            id: second.id,
            title: 'Replacement',
            remoteId: 'new',
          );
        } else {
          final path = await File('${directory.path}/offline.mp4')
              .writeAsBytes([1]);
          await playback.select(second, offlineFile: path);
          expect(opened, isEmpty);
        }
        await playback.select(target);
        expect(calls, 2);
        expect(opened, [file]);
        expect(playback.phase, 'playing');
      });
    }

    for (final switchEpisode in [false, true]) {
      test(
        'late relay releases only its own decoder, switch = $switchEpisode',
        () async {
          playback.dispose();
          final relay = _DelayedRelay();
          final route = _Route();
          final stale = _Player();
          final current = _Player();
          playback = Playback(
            library,
            catalog,
            mediaProxy: relay,
            resolver: _RouteResolver(),
            factory: (_) => current,
            networkFactory: (_) => stale,
          );
          final owner = await library.beginProgressSession(first.id);
          final selecting = playback.select(first);
          await relay.opening.future;
          if (switchEpisode) {
            await playback.select(episodes.first);
          } else {
            await playback.close();
          }
          relay.pending.complete(route);
          await selecting;
          expect(route.closes, 1);
          expect(stale.disposalAttempts, 1);
          expect(stale.started.isCompleted, isFalse);
          expect(current.closed, isFalse);
          expect(playback.phase, switchEpisode ? 'playing' : 'idle');
          expect(playback.episode, switchEpisode ? episodes.first : null);
          expect(
            await library.saveProgressForSession(first.id, 6, owner.revision),
            isTrue,
          );
          if (switchEpisode) {
            await playback.seek(7);
            expect(library.progress[episodes.first.id], 7);
          }
        },
      );
    }

    test(
      'superseded preloads cannot clear a fresh request or open a decoder',
      () async {
        final old = Completer<Uri>();
        final fresh = Completer<Uri>();
        useSource((e) => e == first ? old.future : fresh.future);
        await playback.select(episodes.first);
        final preparing = playback.preload(first);
        expect(playback.preloadingEpisodeId, first.id);
        final selecting = playback.select(episodes[1]);
        expect(playback.preloading, isFalse);
        expect(playback.preloadingEpisodeId, isNull);
        await selecting;
        final preparingNext = playback.preload(second);
        old.complete(file);
        await preparing;
        expect(playback.preloadingEpisodeId, second.id);
        expect(playback.preloading, isTrue);
        expect(opened, isEmpty);
        await playback.close();
        expect(playback.preloading, isFalse);
        expect(playback.preloadingEpisodeId, isNull);
        fresh.complete(nextFile);
        await preparingNext;
        expect(opened, isEmpty);
        expect(playback.phase, 'idle');
      },
    );

    test('local preload bypasses the resolver and hands off its initialized decoder', () async {
      playback.dispose();
      final resolver = _RouteResolver();
      final next = queue[1];
      playback = Playback(
        library,
        catalog,
        resolver: resolver,
        factory: (_) => queue.removeAt(0),
        networkFactory: (_) => throw StateError('unexpected network request'),
      );
      await playback.select(episodes.first);
      await playback.preload(episodes[1]);
      expect(next.value.isInitialized, isTrue);
      expect(next.plays, 0);
      await playback.next();
      expect(next.plays, 1);
      expect(queue, hasLength(1));
      expect(resolver.calls, 0);
    });

    test(
      'a stopped preload cannot overwrite a prepared decoder on reopen',
      () async {
        final stale = queue[1]..waitFor = Completer<void>();
        final fresh = _Player();
        queue.add(fresh);
        await playback.select(episodes.first);
        final preparing = playback.preload(episodes[1]);
        await stale.started.future;
        await playback.handleSystemCommand(PlaybackCommand.stop);
        expect(playback.preloading, isFalse);
        await playback.select(episodes.first);
        await playback.preload(episodes[1]);
        stale.waitFor!.complete();
        await preparing;
        expect(stale.disposalAttempts, 1);
        await playback.next();
        expect(fresh.plays, 1);
        expect(playback.playing, isTrue);
      },
    );

    test(
      'download playback ignores remote plans and retries only the file',
      () async {
        playback.dispose();
        final download = await File('${directory.path}/episode.mp4')
            .writeAsBytes([1, 2, 3]);
        final resolver = _RouteResolver();
        final prepared = _Player();
        final offline = _Player();
        final files = <File>[];
        var networkOpens = 0;
        playback = Playback(
          library,
          catalog.mergeOnline([collection]),
          resolver: resolver,
          preloadNetworkDecoder: true,
          factory: (_) => _Player(),
          networkFactory: (_) {
            networkOpens++;
            return prepared;
          },
          fileFactory: (file) {
            files.add(file);
            if (files.length == 1) return _Player()..broken = true;
            return offline;
          },
        );
        await library.saveProgress(first.id, 4);
        await playback.select(episodes.first);
        await playback.preload(first);
        expect(prepared.value.isInitialized, isTrue);
        await playback.select(
          first,
          offlineFile: download,
          plan: MediaPlan(episodeId: first.id, url: file),
        );
        expect(prepared.closed, isTrue);
        expect(playback.isOfflineFile, isTrue);
        expect(playback.error, contains('下载文件'));
        expect(playback.lastFailureSummary, contains('下载文件 · 初始化'));
        await playback.play();
        expect(playback.playing, isTrue);
        expect(playback.position, 4);
        await playback.seek(8);
        await playback.selectLine('backup');
        await playback.preload(second);
        await playback.next();
        expect(playback.episode, first);
        expect(files, [download, download]);
        await playback.close();
        expect(playback.isOfflineFile, isFalse);
        final reopened = Library(File('${directory.path}/library.json'));
        addTearDown(reopened.dispose);
        await reopened.load();
        expect(reopened.progress[first.id], 8);
        await download.delete();
        await playback.select(first, offlineFile: download);
        await playback.play();
        expect(playback.error, contains('下载文件'));
        expect(playback.error, isNot(contains(directory.path)));
        expect(playback.lastFailureSummary, contains('下载文件 · 打开文件 · 缺失或损坏'));
        expect(playback.lastFailureSummary, isNot(contains(directory.path)));
        expect(library.progress[first.id], 8);
        expect(files, hasLength(2));
        expect(resolver.calls, 1);
        expect(networkOpens, 1);
      },
    );

    test(
      'download completion and system track controls stay offline',
      () async {
        playback.dispose();
        final path = File('${directory.path}/video.mp4');
        await path.writeAsBytes([1]);
        final resolver = _RouteResolver();
        final backend = queue.first;
        playback = Playback(
          library,
          catalog.mergeOnline([collection]),
          resolver: resolver,
          fileFactory: (_) => queue.removeAt(0),
          networkFactory: (_) => throw StateError('unexpected network request'),
        )..autoNext = true;
        await playback.select(first, offlineFile: path);
        backend.value = backend.value.copyWith(
          isCompleted: true,
          isPlaying: false,
        );
        await Future<void>.delayed(Duration.zero);
        expect(playback.episode, first);
        await playback.handleSystemCommand(PlaybackCommand.next);
        expect(playback.episode, first);
        await playback.select(second, offlineFile: path);
        await playback.handleSystemCommand(PlaybackCommand.previous);
        expect(playback.episode, second);
        expect(resolver.calls, 0);
        await playback.close();
        await path.writeAsBytes([]);
        await playback.select(first, offlineFile: path);
        expect(playback.error, contains('下载文件'));
        expect(queue, hasLength(1));
        expect(resolver.calls, 0);
      },
    );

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
        expect(playback.lastFailureSummary, isNull);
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

    test(
      'failed native initialization does not take another window’s session',
      () async {
        final other = Library(File('${directory.path}/library.json'));
        addTearDown(other.dispose);
        await library.saveProgress(first.id, 4);
        final owner = await other.beginProgressSession(first.id);
        final broken = _Player()..broken = true;
        final failed = Playback(
          library,
          catalog,
          resolver: _RouteResolver(),
          networkFactory: (_) => broken,
        );
        addTearDown(failed.dispose);
        await failed.select(first);
        expect(failed.phase, 'failed');
        expect(broken.started.isCompleted, isTrue);
        expect(
          await other.saveProgressForSession(first.id, 5, owner.revision),
          isTrue,
        );
      },
    );

    test('failed native play does not take another window’s session', () async {
      final other = Library(File('${directory.path}/library.json'));
      addTearDown(other.dispose);
      await library.saveProgress(first.id, 4);
      final owner = await other.beginProgressSession(first.id);
      final backend = _Player()..failPlay = true;
      final failed = Playback(
        library,
        catalog,
        resolver: _RouteResolver(),
        networkFactory: (_) => backend,
      );
      addTearDown(failed.dispose);
      await failed.select(first);
      expect(failed.phase, 'failed');
      expect(backend.plays, 1);
      expect(failed.lastFailureSummary, contains('开始播放 · 原因未知'));
      expect(
        await other.saveProgressForSession(first.id, 5, owner.revision),
        isTrue,
      );
    });

    test('lookup timeout fails closed and ignores a late URL', () async {
      final pending = Completer<Uri>();
      useSource((e) => pending.future);
      final selecting = playback.select(first);
      expect(playback.loading, isTrue);
      await selecting.timeout(const Duration(seconds: 22));
      expect(playback.error, contains('超时'));
      expect(playback.lastFailureSummary, contains('解析地址 · 超时'));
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

  test('late forward clock samples cannot undo an explicit rewind', () async {
    final episode = episodes.first;
    final backend = queue.first;
    await playback.select(episode);
    backend.value = backend.value.copyWith(
      position: const Duration(seconds: 12),
    );
    await playback.seek(2);
    expect(library.progress[episode.id], 2);
    backend.value = backend.value.copyWith(
      position: const Duration(seconds: 12),
    );
    await playback.pause();
    expect(library.progress[episode.id], 2);
    await playback.close();
    final reopened = Library(File('${directory.path}/library.json'));
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.progress[episode.id], 2);
  });
  test(
    'pausing cannot turn an unchanged stale reading into progress',
    () async {
      playback.dispose();
      var now = Duration.zero;
      final episode = episodes.first;
      final backend = queue.first;
      playback = Playback(
        library,
        catalog,
        factory: (_) => backend,
        elapsed: () => now,
      );
      await playback.select(episode);
      await playback.seek(2);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 12),
      );
      now += const Duration(seconds: 12);
      await playback.pause();
      expect(library.progress[episode.id], 2);
      await playback.play();
      backend.value = backend.value.copyWith(
        position: const Duration(milliseconds: 12050),
      );
      await playback.close();
      expect(library.progress[episode.id], 12);
    },
  );
  test(
    'an early keyframe cannot lower progress or block a later clock',
    () async {
      playback.dispose();
      var now = Duration.zero;
      final episode = episodes.first;
      final backend = queue.first;
      playback = Playback(
        library,
        catalog,
        factory: (_) => backend,
        elapsed: () => now,
      );
      await library.saveProgress(episode.id, 6);
      await playback.select(episode);
      expect(playback.positionMilliseconds, 6000);
      backend.value = backend.value.copyWith(
        position: const Duration(milliseconds: 5999),
      );
      await playback.pause();
      expect(playback.positionMilliseconds, 5999);
      expect(library.progress[episode.id], 6);
      await playback.seek(6);
      await playback.play();
      backend.value = backend.value.copyWith(
        position: const Duration(milliseconds: 5820),
        isBuffering: true,
      );
      expect(playback.buffering, isTrue);
      now += const Duration(seconds: 9);
      backend.value = backend.value.copyWith(isBuffering: false);
      now += const Duration(milliseconds: 1300);
      backend.value = backend.value.copyWith(
        position: const Duration(milliseconds: 7120),
      );
      expect(playback.positionMilliseconds, 7120);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 15),
      );
      await playback.pause();
      await playback.close();
      expect(library.progress[episode.id], 7);
    },
  );
  for (final rate in [1.0, 2.0]) {
    test('pause and close save a short post-seek interval at $rate×', () async {
      playback.dispose();
      var now = Duration.zero;
      final episode = episodes.first;
      final backend = queue.first;
      playback = Playback(
        library,
        catalog,
        factory: (_) => backend,
        elapsed: () => now,
      );
      await playback.select(episode);
      await playback.changeSpeed(rate);
      await playback.seek(10);
      now += const Duration(seconds: 3);
      final expected = 10 + (3 * rate).round();
      backend.value = backend.value.copyWith(
        position: Duration(seconds: expected),
      );
      await playback.pause();
      expect(library.progress[episode.id], expected);
      now += const Duration(seconds: 30);
      backend.value = backend.value.copyWith(
        position: const Duration(seconds: 27),
      );
      await playback.close();
      final reopened = Library(File('${directory.path}/library.json'));
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.progress[episode.id], expected);
    });
  }
  test('seek guard counts playing intervals at each confirmed speed', () async {
    playback.dispose();
    var now = Duration.zero;
    final episode = episodes.first;
    final backend = queue.first;
    playback = Playback(
      library,
      catalog,
      factory: (_) => backend,
      elapsed: () => now,
    );
    await playback.select(episode);
    await playback.seek(2);
    now += const Duration(seconds: 2);
    await playback.pause();
    now += const Duration(seconds: 30);
    await playback.changeSpeed(2);
    await playback.play();
    now += const Duration(seconds: 3);
    await playback.changeSpeed(1);
    now += const Duration(seconds: 2);
    backend.value = backend.value.copyWith(
      position: const Duration(seconds: 12),
    );
    await playback.pause();
    expect(library.progress[episode.id], 12);
    await playback.play();
    backend.value = backend.value.copyWith(
      position: const Duration(seconds: 17),
    );
    await playback.close();
    expect(library.progress[episode.id], 12);
  });

  test(
    'stopping during a slow save cannot deactivate a reopened session',
    () async {
      final memory = _MemoryLibrary();
      final session = _FakePlaybackMediaSession();
      final player = Playback(
        memory,
        catalog,
        factory: (_) => _Player(),
        systemMediaSession: session,
      );
      addTearDown(memory.dispose);
      addTearDown(player.dispose);
      await player.select(episodes.first);
      final writing = memory.writing = Completer<void>();
      final stop = session.dispatch(PlaybackCommand.stop);
      expect(player.phase, 'idle');
      final reopening = player.select(episodes[1]);
      writing.complete();
      await Future.wait([stop, reopening]);
      expect(session.active, isTrue);
      expect(session.deactivations, 0);
      expect(player.phase, 'playing');
      await session.dispatch(PlaybackCommand.pause);
      expect(player.phase, 'paused');
      await player.close();
    },
  );

  test(
    'play during registration overrides a pause before initialization',
    () async {
      final memory = _MemoryLibrary();
      final backend = _Player()..waitFor = Completer<void>();
      final session = _FakePlaybackMediaSession();
      final player = Playback(
        memory,
        catalog,
        factory: (_) => backend,
        systemMediaSession: session,
      );
      addTearDown(memory.dispose);
      addTearDown(player.dispose);
      final gate = memory.starting = Completer<void>();
      final selecting = player.select(episodes.first);
      await backend.started.future;
      await player.pause();
      backend.waitFor!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(player.loading, isTrue);
      expect(backend.plays, 0);
      await session.dispatch(PlaybackCommand.play);
      gate.complete();
      await selecting;
      expect(player.phase, 'playing');
      expect(backend.plays, 1);
      expect(backend.pauses, 0);
      await player.close();
    },
  );

  test('pause during progress registration stops the clock and saves the resumed position', () async {
    final memory = _MemoryLibrary();
    final backend = _Player();
    final player = Playback(memory, catalog, factory: (_) => backend);
    addTearDown(memory.dispose);
    addTearDown(player.dispose);
    final id = episodes.first.id;
    memory.positions[id] = 6;
    final gate = memory.starting = Completer<void>();
    final selecting = player.select(episodes.first);
    await backend.started.future;
    await Future<void>.delayed(Duration.zero);
    expect(backend.plays, 1);
    expect(player.loading, isTrue);
    await player.pause();
    expect(backend.value.isPlaying, isFalse);
    expect(memory.writes, isEmpty);
    gate.complete();
    await selecting;
    expect(player.phase, 'paused');
    expect(backend.pauses, 1);
    expect(player.position, 6);
    expect(memory.writes, [6]);
    await player.close();
    expect(memory.positions[id], 6);
  });

  for (final resume in [false, true]) {
    test('startup waits for one native pause, resume = $resume', () async {
      final memory = _MemoryLibrary();
      final backend = _Player()..pausing = Completer<void>();
      final player = Playback(memory, catalog, factory: (_) => backend);
      addTearDown(memory.dispose);
      addTearDown(player.dispose);
      final gate = memory.starting = Completer<void>();
      final selecting = player.select(episodes.first);
      await backend.started.future;
      await Future<void>.delayed(Duration.zero);
      final pause = player.pause();
      final again = player.pause();
      if (resume) await player.play();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(player.loading, isTrue);
      expect(backend.pauses, 1);
      backend.pausing!.complete();
      await Future.wait([selecting, pause, again]);
      expect(player.phase, resume ? 'playing' : 'paused');
      expect(backend.plays, resume ? 2 : 1);
      expect(backend.pauses, 1);
      await player.close();
    });
  }

  test(
    'a failed decoder cannot claim progress while waiting for storage',
    () async {
      final memory = _MemoryLibrary();
      final backend = _Player();
      final player = Playback(memory, catalog, factory: (_) => backend);
      addTearDown(memory.dispose);
      addTearDown(player.dispose);
      final id = episodes.first.id;
      final owner = await memory.beginProgressSession(id);
      final gate = memory.starting = Completer<void>();
      final selecting = player.select(episodes.first);
      await backend.started.future;
      await Future<void>.delayed(Duration.zero);
      expect(player.loading, isTrue);
      expect(backend.plays, 1);
      backend.value = VideoPlayerValue.erroneous('decoder failed');
      gate.complete();
      await selecting;
      expect(player.phase, 'failed');
      expect(backend.disposalAttempts, 1);
      expect(
        await memory.saveProgressForSession(id, 7, owner.revision),
        isTrue,
      );
    },
  );
  for (final switchEpisode in [false, true]) {
    test('cancel a queued session, switch = $switchEpisode', () async {
      final l = _MemoryLibrary();
      final p = Playback(l, catalog, factory: (_) => _Player());
      addTearDown(l.dispose);
      addTearDown(p.dispose);
      final id = episodes.first.id;
      final owner = await l.beginProgressSession(id);
      final gate = l.starting = Completer<void>();
      final selecting = p.select(episodes.first);
      await Future<void>.delayed(Duration.zero);
      expect(p.loading, isTrue);
      final cancel = switchEpisode ? p.next() : p.close();
      gate.complete();
      await Future.wait([selecting, cancel]);
      expect(p.error, isNull);
      expect(l.revision, switchEpisode ? 2 : 1);
      if (switchEpisode) {
        expect(p.episode, episodes[1]);
      } else {
        expect(await l.saveProgressForSession(id, 4, owner.revision), isTrue);
      }
    });
  }
  testWidgets('slow saves cannot time out a seek or pause', (t) async {
    final l = _MemoryLibrary()..writing = Completer<void>();
    final backend = _Player();
    final p = Playback(l, catalog, factory: (_) => backend);
    addTearDown(l.dispose);
    addTearDown(p.dispose);
    final episode = episodes.first;
    await p.select(episode);
    final commands = [p.seek(3)];
    await t.pump();
    for (var i = 4; i <= 15; i++) {
      commands.add(p.seek(i));
      await t.pump();
    }
    commands.add(p.seek(2));
    commands.add(p.pause());
    await t.pump();
    await t.pump(const Duration(seconds: 16));
    expect(p.phase, 'paused');
    expect(backend.closed, isFalse);
    expect(l.writes, [3]);
    await p.play();
    expect(p.playing, isTrue);
    final closing = p.close();
    l.writing!.complete();
    await Future.wait([...commands, closing]);
    expect(l.writes, [3, 2]);
    expect(l.positions[episode.id], 2);
    expect(p.canRetrySave, isFalse);
  });
  testWidgets('slider previews changes and seeks once on release', (t) async {
    final l = _MemoryLibrary();
    final backends = <_Player>[];
    final p = Playback(
      l,
      catalog,
      factory: (_) {
        final backend = _Player();
        backends.add(backend);
        return backend;
      },
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(catalog: catalog, library: l, html: '', player: p),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('播放'));
    await t.pumpAndSettle();
    expect(p.loading, isFalse);
    final slider = find.byType(Slider);
    final bounds = t.getRect(slider);
    await t.dragFrom(
      Offset(bounds.left + 12, bounds.center.dy),
      Offset((bounds.width - 24) * .4, 0),
    );
    await t.pumpAndSettle();
    final target = t.widget<Slider>(slider).value.round();
    expect(target, inInclusiveRange(10, 14));
    expect(backends.first.seeks, 1);
    expect(p.position, target);
    expect(l.positions[p.episode!.id], target);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('a failed write retries the latest checkpoint', (t) async {
    final l = _MemoryLibrary()
      ..writing = Completer<void>()
      ..fail = true;
    final p = Playback(l, catalog, factory: (_) => _Player());
    addTearDown(l.dispose);
    addTearDown(p.dispose);
    await p.select(episodes.first);
    final first = p.seek(4);
    await t.pump();
    final last = p.seek(1);
    await t.pump();
    l.writing!.complete();
    await Future.wait([first, last]);
    expect(p.saveError, contains('保存失败'));
    expect(p.playing, isTrue);
    l.fail = false;
    await p.retrySaves();
    expect(p.saveError, isNull);
    expect(l.positions[episodes.first.id], 1);
    expect(l.orderModes.last, isTrue);
    await p.close();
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
  test(
    'a pending start-over survives retry only until playback succeeds',
    () async {
      final episode = episodes.first;
      await library.saveProgress(episode.id, 11);
      queue.first.broken = true;
      final restarted = queue[1];
      await playback.select(episode, startOver: true);
      expect(playback.error, contains('初始化'));
      expect(playback.lastFailureSummary, contains('从头'));
      expect(library.progress[episode.id], 11);
      await playback.play();
      expect(playback.playing, isTrue);
      expect(playback.position, 0);
      expect(restarted.seeks, 0);
      await playback.seek(7);
      restarted.value = VideoPlayerValue.erroneous('decoder error');
      await playback.play();
      expect(playback.playing, isTrue);
      expect(playback.position, 7);
    },
  );

  test(
    'closing a failed start-over cancels the intent and preserves progress',
    () async {
      final episode = episodes.first;
      await library.saveProgress(episode.id, 11);
      queue.first.failPlay = true;
      await playback.select(episode, startOver: true);
      expect(playback.error, contains('开始播放'));
      await playback.close();
      expect(library.progress[episode.id], 11);
      await playback.select(episode);
      expect(playback.position, 11);
    },
  );

  test(
    'save errors and successful save retries preserve native failure evidence',
    () async {
      final l = _MemoryLibrary()..fail = true;
      addTearDown(l.dispose);
      final backend = _Player();
      final p = Playback(l, catalog, factory: (_) => backend);
      addTearDown(p.dispose);
      await p.select(episodes.first);
      await p.seek(8);
      expect(p.saveError, contains('保存失败'));
      expect(p.lastFailureSummary, isNull);
      backend.value = VideoPlayerValue.erroneous('token=private');
      final failure = p.lastFailureSummary;
      expect(failure, contains('播放器回调 · 原因未知'));
      l.fail = false;
      await p.retrySaves();
      expect(p.saveError, isNull);
      expect(p.lastFailureSummary, failure);
      expect(p.error, contains('原因未知'));
    },
  );

  test('from-start selection retires an unsaved checkpoint', () async {
    final l = _MemoryLibrary()..fail = true;
    addTearDown(l.dispose);
    final p = Playback(l, catalog, factory: (_) => _Player());
    addTearDown(p.dispose);
    final episode = episodes.first;
    await p.select(episode);
    await p.seek(9);
    await p.close();
    expect(p.canRetrySave, isTrue);

    l.fail = false;
    await p.select(episode, startOver: true);
    expect(p.position, 0);
    expect(p.canRetrySave, isFalse);
    expect(l.positions[episode.id], isNull);
    await p.close();
  });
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
        final observed = <int>[];
        playback.progressChanges.addListener(() {
          observed.add(playback.resumeSeconds(episode.id));
        });
        await playback.select(episode);
        expect(playback.playing, isTrue);
        expect(playback.temporaryNotice, contains('仅在本窗口有效'));
        expect(playback.temporaryNotice, isNot(contains(directory.path)));
        expect(playback.position, 6);
        expect(observed.last, 6);
        await playback.seek(13);
        await playback.close();
        expect(observed.last, 13);
        expect(library.progress[episode.id], isNull);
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
        expect(observed.last, 17);
        expect(playback.resumeSeconds(episodes.last.id), 4);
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
    while (playback.loading || !playback.playing) {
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

  test('a rejected paused change cannot break resume', () async {
    final backend = queue.first;
    await playback.select(episodes.first);
    await playback.changeSpeed(1.25);
    await playback.pause();
    backend.rejectSpeed = true;
    await playback.changeSpeed(1.5);
    expect(backend.value.playbackSpeed, 1.25);
    expect(playback.speedNotice, contains('恢复播放后'));
    await playback.play();
    expect(playback.playing, isTrue);
    expect(playback.speedNotice, contains('不支持'));
    expect(playback.speed, 1.25);
    expect(backend.value.playbackSpeed, 1.25);
    expect(backend.rate, 1.25);
    expect(backend.closed, isFalse);
    await playback.pause();
    await playback.play();
    expect(playback.playing, isTrue);
    backend.rejectSpeed = false;
    await playback.changeSpeed(1.5);
    expect(backend.rate, 1.5);
    expect(playback.speedNotice, isNull);
  });
  testWidgets('slow rate change is outside the resume timeout', (t) async {
    final l = _MemoryLibrary();
    final backend = _Player();
    final p = Playback(l, catalog, factory: (_) => backend);
    addTearDown(l.dispose);
    addTearDown(p.dispose);
    await p.select(episodes.first);
    await p.pause();
    await p.changeSpeed(1.5);
    final gate = backend.settingSpeed = Completer<void>();
    final resume = p.play();
    await t.pump();
    await t.pump(const Duration(seconds: 16));
    await resume;
    expect(p.playing, isTrue);
    expect(p.speedNotice, contains('超时'));
    expect(p.speed, 1);
    gate.complete();
    await t.pump();
    expect(p.speed, 1.5);
    expect(p.speedNotice, isNull);
    await p.close();
  });
  testWidgets('cancelled pending speed change does not resume playback', (
    t,
  ) async {
    final l = _MemoryLibrary();
    final backend = _Player();
    final p = Playback(l, catalog, factory: (_) => backend);
    addTearDown(l.dispose);
    addTearDown(p.dispose);
    await p.select(episodes.first);
    final gate = backend.settingSpeed = Completer<void>();
    final changing = p.changeSpeed(1.5);
    final resume = p.play();
    await t.pump();
    expect(p.speedPending, isTrue);
    p.cancelSpeedChange();
    expect(p.speedNotice, contains('取消'));
    gate.complete();
    await changing;
    await resume;
    await t.pump();
    expect(p.playing, isFalse);
    expect(p.speedPending, isFalse);
    await p.close();
  });
  for (final outcome in ['resume', 'reject', 'pause', 'switch']) {
    testWidgets('resume during a pending speed change: $outcome', (t) async {
      final l = _MemoryLibrary();
      final first = queue.first;
      final second = queue[1];
      final p = Playback(l, catalog, factory: (_) => queue.removeAt(0));
      addTearDown(l.dispose);
      addTearDown(p.dispose);
      await p.select(episodes.first);
      final gate = first.settingSpeed = Completer<void>();
      final changing = p.changeSpeed(1.5);
      await p.pause();
      final resume = p.play();
      await t.pump();
      expect(first.plays, 1);
      expect(p.speedNotice, contains('继续播放'));
      await t.pump(const Duration(seconds: 16));
      await Future.wait([changing, resume]);
      expect(p.phase, 'paused');
      expect(first.closed, isFalse);
      expect(p.speedNotice, contains('超时'));
      if (outcome == 'pause') await p.pause();
      if (outcome == 'switch') await p.next();
      if (outcome == 'reject') {
        gate.completeError(UnsupportedError('speed'));
      } else {
        gate.complete();
      }
      await t.pump();
      expect(p.error, isNull);
      expect(p.speedPending, isFalse);
      expect(p.playing, outcome != 'pause');
      if (outcome == 'switch') {
        expect(first.plays, 1);
        expect(second.plays, 1);
        expect(p.episode, episodes[1]);
        expect(p.speed, 1);
      } else {
        expect(first.plays, outcome == 'pause' ? 1 : 2);
        expect(p.speed, outcome == 'reject' ? 1 : 1.5);
        expect(first.value.playbackSpeed, p.speed);
      }
      expect(p.speedNotice, outcome == 'reject' ? contains('不支持') : isNull);
      await p.close();
    });
  }
  testWidgets('failed speed restore is visible and recoverable', (t) async {
    final l = _MemoryLibrary();
    final p = Playback(l, catalog, factory: (_) => queue.removeAt(0));
    queue[1].rejectSpeed = true;
    await t.pumpWidget(
      Theater(
        home: Lounge(catalog: catalog, library: l, html: '', player: p),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('播放'));
    await t.pumpAndSettle();
    await p.changeSpeed(1.5);
    await p.next();
    await t.pumpAndSettle();
    expect(p.playing, isTrue);
    expect(p.speed, 1);
    expect(find.textContaining('倍速恢复失败'), findsOneWidget);
    await p.next();
    await p.changeSpeed(1.25);
    await t.pumpAndSettle();
    expect(p.speed, 1.25);
    expect(find.textContaining('倍速恢复失败'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });
  for (final switchEpisode in [false, true]) {
    testWidgets('late speed reply, switch = $switchEpisode', (t) async {
      final l = _MemoryLibrary();
      final p = Playback(l, catalog, factory: (_) => queue.removeAt(0));
      addTearDown(l.dispose);
      addTearDown(p.dispose);
      final gate = queue[1].settingSpeed = Completer<void>();
      await p.select(episodes.first);
      await p.changeSpeed(1.5);
      final next = p.next();
      await t.pump();
      await t.pump(const Duration(seconds: 16));
      await next;
      expect(p.playing, isTrue);
      expect(p.speedNotice, contains('超时'));
      expect(p.speedPending, isTrue);
      if (switchEpisode) {
        await p.next();
        await p.changeSpeed(1.25);
      }
      gate.complete();
      await t.pump();
      expect(p.speedPending, isFalse);
      expect(p.speedNotice, isNull);
      expect(p.speed, switchEpisode ? 1.25 : 1.5);
      await p.close();
    });
  }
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

  test(
    'system media commands keep active playback in the background',
    () async {
      final session = _FakePlaybackMediaSession();
      final backend = queue.first;
      final p = Playback(
        library,
        catalog,
        factory: (_) => queue.removeAt(0),
        systemMediaSession: session,
      );
      addTearDown(p.dispose);

      await p.select(episodes.first);
      await Future<void>.delayed(Duration.zero);
      expect(session.active, isTrue);
      expect(session.snapshots.last.playing, isTrue);

      backend.value = backend.value.copyWith(isPlaying: false);
      await Future<void>.delayed(Duration.zero);
      expect(session.snapshots.last.playing, isFalse);
      backend.value = backend.value.copyWith(isPlaying: true);
      await Future<void>.delayed(Duration.zero);
      expect(session.snapshots.last.playing, isTrue);

      p.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(p.playing, isTrue);

      await session.dispatch(PlaybackCommand.pause);
      expect(p.playing, isFalse);
      await session.dispatch(PlaybackCommand.play);
      expect(p.playing, isTrue);
      await session.dispatch(
        PlaybackCommand.seekTo,
        position: const Duration(seconds: 7),
      );
      expect(p.position, 7);
      await session.dispatch(PlaybackCommand.seekBack);
      expect(p.position, 2);
      await session.dispatch(PlaybackCommand.seekForward);
      expect(p.position, 7);
      await session.dispatch(PlaybackCommand.next);
      expect(p.episode?.id, episodes[1].id);
      await session.dispatch(PlaybackCommand.previous);
      expect(p.episode?.id, episodes.first.id);

      await session.dispatch(PlaybackCommand.stop);
      expect(p.episode, isNull);
      expect(session.active, isFalse);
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
    'a seek, pause, buffering and a static clock are not playback progress',
    () async {
      playback.dispose();
      var now = Duration.zero;
      playback = Playback(
        library,
        catalog,
        elapsed: () => now,
        factory: (_) => queue.removeAt(0),
      );
      final backend = queue.first;
      final next = queue[1];
      await library.saveProgress(episodes.first.id, 11);
      await playback.select(episodes.first);
      await playback.seek(18);
      now = const Duration(seconds: 2);
      await playback.pause();
      await playback.play();
      backend.value = backend.value.copyWith(isBuffering: true);
      now = const Duration(seconds: 8);
      backend.value = backend.value.copyWith(isBuffering: false);
      expect(playback.lastFailureSummary, isNull);
      expect(playback.error, isNull);
      expect(backend.seeks, 2);
      backend.value = VideoPlayerValue.erroneous(
        'https://secret.test?token=123',
      );
      expect(playback.error, contains('原因未知'));
      expect(
        playback.lastFailureSummary,
        '内置样片 · 播放器回调 · 原因未知 · 8000 毫秒 · 续播 · 时钟未前进',
      );
      await playback.play();
      expect(playback.position, 18);
      now += const Duration(seconds: 2);
      next.value = next.value.copyWith(position: const Duration(seconds: 20));
      next.value = VideoPlayerValue.erroneous('Authorization: Bearer secret');
      final summary = playback.lastFailureSummary;
      expect(summary, '内置样片 · 播放器回调 · 原因未知 · 2000 毫秒 · 续播 · 时钟已前进');
      await playback.close();
      expect(playback.lastFailureSummary, summary);
      playback.dispose();
      expect(playback.lastFailureSummary, isNull);
      playback = Playback(library, catalog);
      expect(playback.lastFailureSummary, isNull);
    },
  );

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

  group('V6 bounded playback evidence', () {
    test(
      'unreadable diagnostic values preserve command failure and release',
      () async {
        playback.dispose();
        final backend = _EvidencePlayer();
        playback = Playback(library, catalog, factory: (_) => backend);
        await playback.select(episodes.first);
        backend.unreadable = true;
        final snapshot = playback.evidenceSnapshot;
        expect(snapshot.backend, isNotNull);
        expect(snapshot.positionMs, isNull);
        expect(snapshot.playing, isNull);
        expect(snapshot.buffering, isNull);
        backend.unreadable = false;
        backend.pauseFailsUnreadably = true;
        await playback.pause();
        expect(playback.error, isNotNull);
        await backend.startedDisposal.future;
        final failure = playback.playbackEvidence.firstFailure!;
        expect(failure.attempt.stage, PlaybackStage.pause);
        expect(failure.samples.last.snapshot.backend, snapshot.backend);
        expect(failure.samples.last.snapshot.positionMs, isNull);
        expect(backend.disposalAttempts, 1);
        expect(jsonEncode(failure.toJson()), isNot(contains('private')));
      },
    );
    test(
      'snapshot reads one raw value and leaves diagnostic history unchanged',
      () async {
        playback.dispose();
        var now = const Duration(microseconds: 125);
        final backend = _EvidencePlayer();
        playback = Playback(
          library,
          catalog,
          factory: (_) => backend,
          elapsed: () => now,
        );
        final empty = playback.evidenceSnapshot;
        expect(empty.backend, isNull);
        expect(empty.positionMs, isNull);
        expect(empty.playing, isNull);
        await library.saveProgress(episodes.first.id, 6);
        await playback.select(episodes.first);
        backend.value = backend.value.copyWith(
          position: const Duration(milliseconds: 5999),
          isBuffering: true,
        );
        final history = jsonEncode(playback.playbackEvidence.toJson());
        backend.reads = 0;
        now = const Duration(microseconds: 500);
        final snapshot = playback.evidenceSnapshot;
        expect(backend.reads, 1);
        expect(snapshot.positionMs, 5999);
        expect(snapshot.buffering, isTrue);
        expect(snapshot.playing, isTrue);
        expect(snapshot.initialized, isTrue);
        expect(snapshot.hasError, isFalse);
        expect(snapshot.elapsedUs, 500);
        expect(snapshot.clock, PlaybackEvidenceClock.injected);
        expect(playback.resumeSeconds(episodes.first.id), 6);
        expect(jsonEncode(playback.playbackEvidence.toJson()), history);
        backend.silentValue = backend.value.copyWith(
          position: const Duration(milliseconds: 6105),
        );
        expect(playback.evidenceSnapshot.positionMs, 6105);
        expect(jsonEncode(playback.playbackEvidence.toJson()), history);
        expect(snapshot.positionMs, 5999);
      },
    );

    test(
      'pending and completed seeks never replace raw evidence with targets',
      () async {
        final backend = queue.first;
        await playback.select(episodes.first);
        backend.value = backend.value.copyWith(
          position: const Duration(seconds: 6),
        );
        backend.seeking = Completer<void>();
        final seeking = playback.seek(20);
        final pending = playback.evidenceSnapshot;
        expect(pending.seekPending, isTrue);
        expect(pending.positionMs, 6000);
        backend.seeking!.complete();
        await seeking;
        backend.value = backend.value.copyWith(
          position: const Duration(milliseconds: 5900),
        );
        final completed = playback.evidenceSnapshot;
        expect(completed.seekPending, isFalse);
        expect(completed.positionMs, 5900);
        expect(playback.resumeSeconds(episodes.first.id), 20);
        await playback.pause();
        expect(library.progress[episodes.first.id], 20);
      },
    );

    test(
      'two failures and successful retry keep the first failure until disposal',
      () async {
        final first = queue.first;
        final second = queue[1];
        final third = queue[2];
        await playback.select(episodes.first);
        first.value = first.value.copyWith(
          position: const Duration(seconds: 2),
        );
        first.value = VideoPlayerValue.erroneous('private first error');
        final failure = playback.playbackEvidence.firstFailure!;
        final frozen = jsonEncode(failure.toJson());
        expect(failure.samples.last.snapshot.hasError, isTrue);
        expect(failure.attempt.attempt, 1);
        await playback.play();
        second.value = VideoPlayerValue.erroneous('private second error');
        await playback.play();
        third.value = third.value.copyWith(
          position: const Duration(seconds: 4),
        );
        final report = playback.playbackEvidence;
        expect(report.firstFailure, same(failure));
        expect(jsonEncode(failure.toJson()), frozen);
        expect(report.attempts.map((attempt) => attempt.outcome), [
          PlaybackAttemptOutcome.failed,
          PlaybackAttemptOutcome.failed,
          PlaybackAttemptOutcome.observedProgress,
        ]);
        expect(report.attempts.map((attempt) => attempt.parentAttempt), [
          null,
          1,
          2,
        ]);
        expect(
          report.attempts.map((attempt) => attempt.backend).toSet(),
          hasLength(3),
        );
        await playback.close();
        expect(playback.playbackEvidence.firstFailure, same(failure));
        expect(
          playback.playbackEvidence.attempts.last.outcome,
          PlaybackAttemptOutcome.closed,
        );
        playback.dispose();
        expect(playback.playbackEvidence.samples, isEmpty);
        expect(playback.playbackEvidence.attempts, isEmpty);
        expect(playback.playbackEvidence.firstFailure, isNull);
        playback = Playback(library, catalog);
        expect(playback.playbackEvidence.firstFailure, isNull);
      },
    );

    test(
      'history capacities and truncation leave first failure immutable',
      () async {
        playback.dispose();
        final opened = <_Player>[];
        playback = Playback(
          library,
          catalog,
          factory: (_) {
            final backend = _Player();
            opened.add(backend);
            return backend;
          },
        );
        await playback.select(episodes.first);
        for (var i = 0; i < 90; i++) {
          opened.last.value = opened.last.value.copyWith(isBuffering: i.isEven);
        }
        opened.last.value = VideoPlayerValue.erroneous('private');
        final failure = playback.playbackEvidence.firstFailure!;
        final frozen = jsonEncode(failure.toJson());
        expect(
          failure.samples,
          hasLength(PlaybackEvidenceHistory.sampleCapacity),
        );
        expect(failure.samplesTruncated, greaterThan(0));
        for (var i = 0; i < 20; i++) {
          await playback.select(episodes.first);
        }
        final report = playback.playbackEvidence;
        expect(report.samples, hasLength(64));
        expect(report.attempts, hasLength(16));
        expect(report.attemptsTruncated, 5);
        expect(report.samplesTruncated, greaterThan(failure.samplesTruncated));
        expect(jsonEncode(report.firstFailure!.toJson()), frozen);
        for (var i = 1; i < report.samples.length; i++) {
          expect(report.samples[i].seq, report.samples[i - 1].seq + 1);
          expect(
            report.samples[i].snapshot.elapsedUs,
            greaterThanOrEqualTo(report.samples[i - 1].snapshot.elapsedUs),
          );
        }
        expect(() => report.samples.clear(), throwsUnsupportedError);
        expect(() => report.attempts.clear(), throwsUnsupportedError);
        expect(() => failure.samples.clear(), throwsUnsupportedError);
      },
    );

    test(
      'retired callbacks and initialization cannot change a newer attempt',
      () async {
        playback.dispose();
        final first = _EvidencePlayer()..waitFor = Completer<void>();
        final second = _EvidencePlayer();
        final pending = <_Player>[first, second];
        playback = Playback(
          library,
          catalog,
          factory: (_) => pending.removeAt(0),
        );
        final starting = playback.select(episodes.first);
        await first.started.future;
        await playback.select(episodes[1]);
        final current = playback.evidenceSnapshot;
        final history = jsonEncode(playback.playbackEvidence.toJson());
        for (final callback in first.retiredListeners) {
          callback();
        }
        first.waitFor!.complete();
        await starting;
        expect(jsonEncode(playback.playbackEvidence.toJson()), history);
        expect(playback.evidenceSnapshot.backend, current.backend);
        expect(playback.playbackEvidence.firstFailure, isNull);
        expect(
          playback.playbackEvidence.attempts.first.outcome,
          PlaybackAttemptOutcome.cancelled,
        );
        final replacement = Playback(
          library,
          catalog,
          factory: (_) => _Player(),
        );
        await replacement.select(episodes[1]);
        expect(replacement.generation, 1);
        expect(replacement.evidenceSnapshot.player, isNot(current.player));
        expect(replacement.evidenceSnapshot.backend, isNot(current.backend));
        await replacement.close();
        replacement.dispose();
      },
    );

    test(
      'whitelist excludes source metadata and native exception contents',
      () async {
        playback.dispose();
        const secrets = [
          'https://private.example.test/episode?token=credential',
          'private.example.test',
          r'C:\private\library.json',
          '私有标题',
          'private-series-987654',
          'Authorization',
          'credential',
        ];
        final backend = _Player();
        playback = Playback(
          library,
          catalog,
          source: _Source((_) async => Uri.parse(secrets.first)),
          networkFactory: (_) => backend,
        );
        await playback.select(
          Episode.online(
            id: secrets[4],
            title: secrets[3],
            remoteId: secrets[4],
          ),
        );
        backend.value = VideoPlayerValue.erroneous(secrets.join(' '));
        final encoded = jsonEncode(playback.playbackEvidence.toJson());
        final summary = playback.playbackEvidenceSummary;
        for (final secret in secrets) {
          expect(encoded, isNot(contains(secret)));
          expect(summary, isNot(contains(secret)));
        }
        expect(
          playback.playbackEvidence.firstFailure!.attempt.failureKind,
          PlaybackFailureKind.unknown,
        );
      },
    );
  });
}
