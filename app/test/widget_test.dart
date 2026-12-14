import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/playback.dart';

// Real file I/O is covered in playback_test outside the widget fake clock.
class _WidgetLibrary extends Library {
  _WidgetLibrary() : super(File('unused.json'));
  int revision = 0;
  @override
  Future<ProgressSession> beginProgressSession(String episodeId) async =>
      ProgressSession(revision: ++revision, seconds: 0);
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
