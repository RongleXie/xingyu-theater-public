import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/remote.dart';

class _Decoder extends ValueNotifier<VideoPlayerValue>
    implements PlaybackBackend {
  _Decoder() : super(const VideoPlayerValue(duration: Duration(seconds: 30)));

  @override
  Widget get surface => const Text('test video');

  @override
  Future<void> initialize() async {
    value = value.copyWith(isInitialized: true);
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);

  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    super.dispose();
  }
}

void main() {
  final data = jsonDecode(File('assets/catalog.json').readAsStringSync());
  final items = data['items'] as List;
  for (final item in items.skip(1)) {
    item['genre'] = '共同分类';
  }
  final longSeries = items.firstWhere((item) => item['id'] == 'roof');
  longSeries['episodes'] = [
    for (var i = 1; i <= 79; i++)
      {
        'id': 'roof-$i',
        'title': '剧集 $i',
        'asset': 'assets/media/dawn.mp4',
      },
  ];
  final catalog = Catalog.parse(jsonEncode(data));

  Future<Playback> boot(WidgetTester t, {bool failFirst = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 720);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final library = await Library.temporary();
    await library.setFavorite('train', true);
    await library.setFavorite('ballad', true);
    final player = Playback(
      library,
      catalog,
      factory: (_) {
        if (failFirst) {
          failFirst = false;
          throw StateError('first attempt');
        }
        return _Decoder();
      },
    );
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
    await t.pumpAndSettle();
    return player;
  }

  Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pumpAndSettle();
  }

  Finder button(String id) => find.byKey(ValueKey(id));

  void focused(WidgetTester t, String id) {
    expect(t.widget<TextButton>(button(id)).focusNode!.hasFocus, isTrue);
    expect(button(id).hitTestable(), findsOneWidget);
  }

  for (final search in [true, false]) {
    final name = search ? 'search' : 'category';
    testWidgets('$name returns to the selected row and latest episode', (
      t,
    ) async {
      final player = await boot(t, failFirst: true);
      await t.tap(button(search ? 'action-2' : 'action-0'));
      await t.pumpAndSettle();
      if (search) {
        await t.enterText(find.byType(TextField), '没有结果');
        await t.pumpAndSettle();
        expect(find.textContaining('没有找到'), findsOneWidget);
        await t.enterText(find.byType(TextField), '共同');
      } else {
        await t.tap(find.text('共同分类'));
      }
      await t.pumpAndSettle();
      expect(button('tide'), findsNothing);
      await t.ensureVisible(button('ballad'));
      await t.pumpAndSettle();
      final top = t.getTopLeft(button('ballad')).dy;
      await t.tap(button('ballad'));
      await t.pumpAndSettle();
      focused(t, 'ballad-1');
      await key(t, LogicalKeyboardKey.arrowRight);
      await key(t, LogicalKeyboardKey.enter);
      expect(player.episode?.id, 'ballad-2');
      expect(find.text('重试'), findsOneWidget);
      await key(t, LogicalKeyboardKey.enter);
      expect(player.playing, isTrue);
      await key(t, LogicalKeyboardKey.mediaTrackNext);
      expect(player.episode?.id, 'ballad-3');
      await key(t, LogicalKeyboardKey.escape);
      focused(t, 'ballad-3');
      await key(t, LogicalKeyboardKey.escape);
      focused(t, 'ballad');
      expect(t.getTopLeft(button('ballad')).dy, closeTo(top, 1));
      expect(button('tide'), findsNothing);
      if (search) {
        final field = t.widget<TextField>(find.byType(TextField));
        expect(field.controller!.text, '共同');
      }
      await key(t, LogicalKeyboardKey.enter);
      expect(button('ballad-1'), findsOneWidget);
    });
  }

  testWidgets('cancel failed playback on the last page of a long series', (
    t,
  ) async {
    await boot(t, failFirst: true);
    await t.tap(button('action-0'));
    await t.pumpAndSettle();
    await t.tap(button('roof'));
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.end);
    focused(t, 'roof-79');
    await key(t, LogicalKeyboardKey.enter);
    expect(find.text('重试'), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    focused(t, 'roof-79');
    await key(t, LogicalKeyboardKey.home);
    focused(t, 'roof-1');
    await key(t, LogicalKeyboardKey.escape);
    focused(t, 'roof');
  });

  testWidgets('removing the selected favorite returns to its neighbor', (
    t,
  ) async {
    await boot(t);
    await t.tap(button('action-1'));
    await t.pumpAndSettle();
    await t.tap(button('ballad'));
    await t.pumpAndSettle();
    await t.tap(find.text('已收藏'));
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.escape);
    expect(button('ballad'), findsNothing);
    focused(t, 'train');
  });

  testWidgets('phone command and keyboard return to the same episode', (
    t,
  ) async {
    final player = await boot(t);
    await key(t, LogicalKeyboardKey.enter);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.enter);
    final dynamic state = t.state(find.byType(Lounge));
    final remote = state.remote as RemoteServer;
    expect(remote.snapshot()['episode'], 'lantern-2');
    await remote.command('select', 'lantern-3', player.generation);
    await t.pumpAndSettle();
    expect(player.episode?.id, 'lantern-3');
    await key(t, LogicalKeyboardKey.escape);
    focused(t, 'lantern-3');
    await key(t, LogicalKeyboardKey.enter);
    expect(remote.snapshot()['episode'], 'lantern-3');
    await key(t, LogicalKeyboardKey.escape);
  });
}
