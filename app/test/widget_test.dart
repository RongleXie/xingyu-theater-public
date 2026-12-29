import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/system_media_session.dart';

import 'support/test_decoder.dart';

// Real file I/O is covered in playback_test outside the widget fake clock.
class _WidgetLibrary extends Library {
  _WidgetLibrary() : super(File('unused.json'));
  @override
  File? get downloadsFile => null;
  @override
  File? get profilesFile => null;
  int revision = 0;
  @override
  Future<ProgressSession> beginProgressSession(
    String episodeId, {
    bool Function()? isCurrent,
    bool resetProgress = false,
  }) async {
    if (isCurrent?.call() == false) throw const ProgressSessionCancelled();
    if (resetProgress) progress.remove(episodeId);
    final owner = ++revision;
    return ProgressSession(revision: owner, seconds: progress[episodeId] ?? 0);
  }

  @override
  final progress = <String, int>{};

  @override
  Future<bool> saveProgressForSession(
    String episodeId,
    int seconds,
    int owner, {
    bool preserveOrder = false,
  }) async {
    if (owner != revision) return false;
    progress[episodeId] = seconds;
    return true;
  }
}

class _TestSession extends UnsupportedPlaybackMediaSession {
  PlaybackCommandHandler? dispatch;
  @override
  bool get supportsBackgroundAudio => true;
  @override
  Future<void> activate(PlaybackCommandHandler onCommand) async {
    dispatch = onCommand;
  }

  @override
  Future<void> deactivate() async {
    dispatch = null;
  }
}

class _WidgetDecoder extends TestDecoder {
  _WidgetDecoder({this.initialization});

  final Completer<void>? initialization;
  int taps = 0;
  int plays = 0;
  int releases = 0;

  @override
  Widget get surface => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => taps++,
    child: const Center(child: Text('test video')),
  );

  @override
  Future<void> initialize() async {
    await initialization?.future;
    if (releases == 0) await super.initialize();
  }

  @override
  Future<void> play() async {
    plays++;
    await super.play();
  }

  @override
  Future<void> dispose() async {
    releases++;
    await super.dispose();
  }
}

class _CorruptingLibrary extends _WidgetLibrary {
  @override
  Future<void> setFavorite(String id, bool selected) =>
      Future<void>.error(const FormatException('invalid profile'));
}

class _ExitingLibrary extends _WidgetLibrary {
  final writes = Completer<void>();
  int flushes = 0;

  @override
  Future<void> flush() {
    flushes++;
    return writes.future;
  }
}

class _ExitingPlayer extends Playback {
  _ExitingPlayer(super.library, super.catalog);
  final saved = Completer<void>();
  int closes = 0;

  @override
  Future<void> close() {
    closes++;
    return saved.future;
  }
}

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  Future<void> boot(WidgetTester t) async {
    final library = _WidgetLibrary();
    final player = Playback(
      library,
      catalog,
      factory: (_) => throw StateError('test missing decoder'),
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          player: player,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> openFirstEpisode(
    WidgetTester t,
    Library library,
    Playback player,
  ) async {
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          player: player,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tide')));
    await t.pumpAndSettle();
    final episode = find.byKey(const ValueKey('tide-1'));
    await t.ensureVisible(episode);
    await t.tap(episode);
    await t.pump();
  }

  testWidgets('loading is announced once and Escape cancels a late decoder', (
    t,
  ) async {
    t.view.physicalSize = const Size(640, 360);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final semantics = t.ensureSemantics();
    try {
      final library = _WidgetLibrary();
      final gate = Completer<void>();
      final blocked = _WidgetDecoder(initialization: gate);
      final recovered = _WidgetDecoder();
      var opens = 0;
      final player = Playback(
        library,
        catalog,
        factory: (episode) => episode.id != 'tide-1'
            ? TestDecoder()
            : opens++ == 0
            ? blocked
            : recovered,
      );
      await openFirstEpisode(t, library, player);
      const message = '正在准备播放…';
      final status = find.bySemanticsLabel(message);
      expect(player.loading, isTrue);
      expect(status, findsOneWidget);
      expect(
        t.getSemantics(status),
        matchesSemantics(label: message, isLiveRegion: true),
      );
      expect(t.getSize(status).width, lessThanOrEqualTo(320));
      expect(
        t
            .widget<IgnorePointer>(
              find
                  .ancestor(of: status, matching: find.byType(IgnorePointer))
                  .first,
            )
            .ignoring,
        isTrue,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(player.episode, isNull);
      expect(status, findsNothing);
      expect(find.byKey(const ValueKey('tide-1')), findsOneWidget);
      gate.complete();
      await t.pumpAndSettle();
      expect(blocked.plays, 0);
      expect(blocked.releases, 1);
      expect(opens, 1);
      expect(t.takeException(), isNull);

      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(opens, 2);
      expect(player.episode?.id, 'tide-1');
      expect(player.playing, isTrue);
      expect(status, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'waiting feedback recovers and leaves pointer and keyboard usable',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        final origin = t.binding.clock.now();
        final library = _WidgetLibrary();
        final decoder = _WidgetDecoder();
        final player = Playback(
          library,
          catalog,
          factory: (episode) =>
              episode.id == 'tide-1' ? decoder : TestDecoder(),
          elapsed: () => t.binding.clock.now().difference(origin),
        );
        await openFirstEpisode(t, library, player);
        await t.pumpAndSettle();
        decoder.value = decoder.value.copyWith(
          position: const Duration(seconds: 6),
        );
        await t.pump();
        const message = '播放暂未前进，正在等待恢复';
        final status = find.bySemanticsLabel(message);
        expect(status, findsNothing);
        await t.pump(const Duration(seconds: 5));
        expect(status, findsOneWidget);
        expect(
          t.getSemantics(status),
          matchesSemantics(label: message, isLiveRegion: true),
        );
        expect(find.byKey(const ValueKey('playToggle')), findsNothing);
        await t.tapAt(t.getCenter(status));
        await t.pump();
        expect(decoder.taps, 1);
        expect(find.byKey(const ValueKey('playToggle')), findsOneWidget);

        decoder.value = decoder.value.copyWith(
          position: const Duration(seconds: 7),
        );
        await t.pump();
        expect(status, findsNothing);
        expect(player.error, isNull);
        await t.pump(const Duration(seconds: 5));
        expect(status, findsOneWidget);
        expect(find.byKey(const ValueKey('playToggle')), findsNothing);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('playToggle')), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(player.playing, isFalse);
        expect(status, findsNothing);
        await t.pump(const Duration(seconds: 30));
        expect(player.error, isNull);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(player.episode, isNull);
        expect(status, findsNothing);
        expect(decoder.releases, 1);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
      } finally {
        semantics.dispose();
      }
    },
  );

  for (final keyboard in [false, true]) {
    testWidgets(
      'a sustained stall supports ${keyboard ? 'keyboard' : 'pointer'} retry and returns focus',
      (t) async {
        final origin = t.binding.clock.now();
        final library = _WidgetLibrary();
        final decoders = <_WidgetDecoder>[];
        final opened = <String>[];
        final player = Playback(
          library,
          catalog,
          factory: (episode) {
            if (episode.id != 'tide-1') return TestDecoder();
            opened.add(episode.id);
            final decoder = _WidgetDecoder();
            decoders.add(decoder);
            return decoder;
          },
          elapsed: () => t.binding.clock.now().difference(origin),
        );
        await openFirstEpisode(t, library, player);
        await t.pumpAndSettle();
        decoders.single.value = decoders.single.value.copyWith(
          position: const Duration(seconds: 6),
        );
        await t.pump();
        await t.pump(const Duration(seconds: 5));
        expect(find.text('播放暂未前进，正在等待恢复'), findsOneWidget);
        await t.pump(const Duration(seconds: 20));
        await t.pumpAndSettle();
        expect(player.error, isNotNull);
        expect(find.text('播放暂未前进，正在等待恢复'), findsNothing);
        final retry = find.byKey(const ValueKey('retryPlayback'));
        expect(retry, findsOneWidget);
        if (keyboard) {
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await t.tap(retry);
        }
        await t.pumpAndSettle();
        expect(opened, ['tide-1', 'tide-1']);
        expect(decoders.first.releases, 1);
        expect(player.error, isNull);
        expect(player.playing, isTrue);
        expect(player.position, 6);
        expect(retry, findsNothing);
        decoders.last.value = decoders.last.value.copyWith(
          position: const Duration(seconds: 7),
        );
        await t.pump();
        expect(player.position, 7);
        decoders.last.value = decoders.last.value.copyWith(
          errorDescription: 'fixture failure',
        );
        await t.pumpAndSettle();
        if (keyboard) {
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await t.tap(find.byKey(const ValueKey('returnPlaybackDetail')));
        }
        await t.pumpAndSettle();
        expect(player.episode, isNull);
        expect(find.byKey(const ValueKey('tide-1')), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(opened, ['tide-1', 'tide-1', 'tide-1']);
        expect(player.playing, isTrue);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        expect(decoders.every((decoder) => decoder.releases == 1), isTrue);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('system Stop retires the mounted screen and allows replay', (
    t,
  ) async {
    final library = _WidgetLibrary();
    final session = _TestSession();
    final player = Playback(
      library,
      catalog,
      factory: (_) => TestDecoder(),
      systemMediaSession: session,
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          player: player,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tide')));
    await t.pumpAndSettle();
    final episode = find.byKey(const ValueKey('tide-1'));
    await t.ensureVisible(episode);
    await t.tap(episode);
    await t.pumpAndSettle();
    expect(player.playing, isTrue);
    expect(find.byKey(const ValueKey('playToggle')), findsOneWidget);
    await session.dispatch!(PlaybackCommand.stop);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(player.episode, isNull);
    expect(player.preloading, isFalse);
    expect(find.byKey(const ValueKey('playToggle')), findsNothing);
    expect(episode, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(player.episode?.id, 'tide-1');
    expect(player.playing, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('exit waits for playback and queued writes once', (t) async {
    final library = _ExitingLibrary();
    final player = _ExitingPlayer(library, catalog);
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          player: player,
          html: '',
        ),
      ),
    );
    final nativeReply = Completer<void>();
    if (Platform.isWindows) {
      unawaited(
        t.binding.defaultBinaryMessenger.handlePlatformMessage(
          'studio.xingyu/prepare_exit',
          ByteData(1),
          (_) => nativeReply.complete(),
        ),
      );
      await t.pump();
      expect(player.closes, 1);
      expect(nativeReply.isCompleted, isFalse);
    }
    final first = t.binding.handleRequestAppExit();
    final again = t.binding.handleRequestAppExit();
    var exited = false;
    unawaited(
      first.then<void>((_) {
        exited = true;
      }),
    );
    await t.pump();
    expect(player.closes, 1);
    expect(library.flushes, 1);
    expect(find.text('正在退出…'), findsOneWidget);
    expect(find.text('热门剧'), findsNothing);
    expect(exited, isFalse);
    player.saved.complete();
    await t.pump();
    expect(exited, isFalse);
    library.writes.complete();
    await t.pump();
    expect(await first, AppExitResponse.exit);
    expect(await again, AppExitResponse.exit);
    if (Platform.isWindows) expect(nativeReply.isCompleted, isTrue);
  });

  testWidgets('a stuck final save cannot keep a window open indefinitely', (
    t,
  ) async {
    final library = _ExitingLibrary();
    final player = _ExitingPlayer(library, catalog);
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          player: player,
          html: '',
        ),
      ),
    );
    final exit = t.binding.handleRequestAppExit();
    await t.pump();
    expect(player.closes, 1);
    library.writes.complete();
    await t.pump(const Duration(seconds: 5));
    expect(await exit, AppExitResponse.exit);
    player.saved.complete();
    await t.pump();
  });

  testWidgets('keyboard detail, playback error, retry and return focus', (
    t,
  ) async {
    await boot(t);
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }

    expect(find.text('热门剧'), findsOneWidget);
    await press(LogicalKeyboardKey.enter);
    expect(find.textContaining('第八盏灯'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(find.textContaining('纸上迷城'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await press(LogicalKeyboardKey.enter);
    expect(find.text('重试'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.escape);
    expect(find.text('热门剧'), findsOneWidget);
    await press(LogicalKeyboardKey.enter);
    expect(find.text('返回片库'), findsOneWidget);
  });
  testWidgets('runtime profile corruption is shown and can be recovered', (
    t,
  ) async {
    final library = _CorruptingLibrary();
    final player = Playback(
      library,
      catalog,
      factory: (_) => throw StateError('test missing decoder'),
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          player: player,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tide')));
    await t.pumpAndSettle();
    await t.tap(find.text('收藏本剧'));
    await t.pump();
    expect(find.textContaining('个人片库内容已损坏'), findsOneWidget);
    expect(find.textContaining('当前操作未保存'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('resume and restart actions use the same stable episode', (
    t,
  ) async {
    final library = await Library.temporary();
    await library.saveProgress('tide-2', 12);
    await library.saveProgress('tide-3', 8);
    final player = Playback(library, catalog, factory: (_) => TestDecoder());
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          player: player,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tide')));
    await t.pumpAndSettle();

    const resumeKey = ValueKey('continueWatching');
    const restartKey = ValueKey('restartEpisode');
    final resume = find.byKey(resumeKey);
    final restart = find.byKey(restartKey);
    expect(resume, findsOneWidget);
    expect(find.text('继续观看 0:08'), findsOneWidget);
    expect(restart, findsOneWidget);

    await t.tap(resume);
    await t.pumpAndSettle();
    expect(player.episode?.id, 'tide-3');
    expect(player.position, 8);

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byKey(restartKey), findsOneWidget);
    await t.tap(restart);
    await t.pumpAndSettle();
    expect(player.episode?.id, 'tide-1');
    expect(player.position, 0);
    expect(library.progress.containsKey('tide-1'), isFalse);
    expect(library.progress['tide-2'], 12);
    expect(library.progress['tide-3'], 8);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('five way keys cycle the banner and open the selected title', (
    t,
  ) async {
    await boot(t);
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k, platform: 'android');
      await t.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text(catalog.items[1].summary), findsOneWidget);
    await press(LogicalKeyboardKey.select);
    expect(find.textContaining('站台以南'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(find.text('长街灯火'), findsWidgets);
    await press(LogicalKeyboardKey.select);
    expect(find.textContaining('第八盏灯'), findsOneWidget);
  });
  testWidgets('browse rankings and search offline at TV width', (t) async {
    t.view.physicalSize = const Size(1280, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await boot(t);
    await t.tap(find.text('排行榜'));
    await t.pumpAndSettle();
    await t.tap(find.text('臻果榜'));
    await t.pumpAndSettle();
    expect(
      find.text('1   ${catalog.boards.values.last.first.title}'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('action-2')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '没有这部剧');
    await t.pumpAndSettle();
    expect(find.textContaining('没有找到'), findsOneWidget);
    await t.enterText(find.byType(TextField), '潮汐');
    await t.pumpAndSettle();
    expect(find.text('末班车开往春天'), findsNothing);
    await t.tap(find.byKey(const ValueKey('tide')));
    await t.pumpAndSettle();
    expect(find.text('收藏本剧'), findsOneWidget);
    expect(find.text('预约本剧'), findsOneWidget);
  });
  testWidgets('reference geometry, six columns and keyboard carousel', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final width in [1264.0, 750.0, 640.0, 375.0]) {
      final scale = width / 1264;
      t.view.physicalSize = Size(width, 681 * scale);
      await boot(t);
      final banner = t.getRect(find.byKey(const ValueKey('spotlight')));
      expect(banner.left, closeTo(60.5 * scale, .1));
      expect(banner.top, closeTo(121 * scale, .1));
      expect(banner.width, closeTo(1143 * scale, .1));
      for (final (name, x) in [('play', 87.5), ('detail', 207.5)]) {
        final button = find.byKey(ValueKey('spotlight-$name'));
        final bounds = t.getRect(button);
        expect(bounds.left, closeTo(x * scale, .1));
        expect(bounds.top, closeTo(288 * scale, .1));
        expect(bounds.width, closeTo(106 * scale, .1));
        expect(bounds.height, closeTo(45 * scale, .1));
        expect(
          Focus.of(
            t.element(find.descendant(of: button, matching: find.byType(Text))),
          ).hasFocus,
          name == 'detail',
        );
      }
      expect(banner.height, closeTo(246 * scale, .1));
      for (final (i, id) in [
        'tide',
        'train',
        'roof',
        'radio',
        'bakery',
        'lantern',
      ].indexed) {
        final box = t.getRect(find.byKey(ValueKey(id)));
        expect(box.left, closeTo((60.5 + 191.4 * i) * scale, .1));
        expect(box.top, closeTo(433.45 * scale, 1));
        expect(box.width, closeTo(160 * scale, .1));
      }
    }
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pumpAndSettle();
    expect(find.text(catalog.items[1].summary), findsOneWidget);
    await t.tap(find.text('播放'));
    await t.pumpAndSettle();
    expect(find.textContaining('站台以南'), findsOneWidget);
  });
  testWidgets(
    'screen keyboard filters by initials and backspace restores results',
    (t) async {
      await boot(t);
      await t.tap(find.byKey(const ValueKey('action-2')));
      await t.pumpAndSettle();
      for (final key in ['C', 'X', 'L', 'X']) {
        await t.tap(find.byKey(ValueKey('letter-$key')));
        await t.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('tide')), findsOneWidget);
      expect(find.byKey(const ValueKey('train')), findsNothing);
      await t.tap(find.byKey(const ValueKey('letter-退格')));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'CXL',
      );
    },
  );

  testWidgets(
    'calendar keeps a common left edge and switches from preview to reservations',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1264, 681);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await boot(t);
      await t.tap(find.text('新剧日历'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('待上线')).dx, lessThan(90));
      await t.tap(find.text('已上线'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('tide')), findsOneWidget);
      await t.tap(find.text('已预约'));
      await t.pumpAndSettle();
      expect(find.textContaining('还没有预约'), findsOneWidget);
    },
  );
}
