import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/playback.dart';

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  Future<void> boot(WidgetTester t) async {
    final library = Library(File('unused.json'));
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

    expect(find.text('全部短剧'), findsOneWidget);
    await press(LogicalKeyboardKey.enter);
    expect(find.textContaining('消失的邮戳'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(find.textContaining('退潮线'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await press(LogicalKeyboardKey.enter);
    expect(find.text('重试'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.escape);
    expect(find.text('全部短剧'), findsOneWidget);
    await press(LogicalKeyboardKey.enter);
    expect(find.text('返回片库'), findsOneWidget);
  });
  testWidgets('browse rankings and search offline at TV width', (t) async {
    t.view.physicalSize = const Size(1280, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await boot(t);
    await t.tap(find.text('榜单'));
    await t.pumpAndSettle();
    await t.tap(find.text(catalog.boards.keys.last));
    await t.pumpAndSettle();
    expect(
      find.text('1   ${catalog.boards.values.last.first.title}'),
      findsOneWidget,
    );
    await t.tap(find.text('搜索'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '没有这部剧');
    await t.pumpAndSettle();
    expect(find.textContaining('没有找到'), findsOneWidget);
    await t.enterText(find.byType(TextField), '潮汐');
    await t.pumpAndSettle();
    expect(find.text('末班车开往春天'), findsNothing);
    await t.tap(find.text('潮汐来信'));
    await t.pumpAndSettle();
    expect(find.text('收藏本剧'), findsOneWidget);
    expect(find.text('预约本剧'), findsOneWidget);
  });
}
