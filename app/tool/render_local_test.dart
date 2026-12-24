import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/catalog.dart';

void main() {
  testWidgets('screens', (t) async {
    t.view.physicalSize = const Size(1264, 681);
    t.view.devicePixelRatio = 1;
    await t.runAsync(() async {
      final icons = FontLoader('MaterialIcons');
      icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      for (final family in ['NotoSansSC', 'MaShanZheng']) {
        final loader = FontLoader(family);
        loader.addFont(rootBundle.load('assets/fonts/$family.ttf'));
        await loader.load();
      }
    });
    final catalog = Catalog.parse(
      File('assets/catalog.json').readAsStringSync(),
    );
    final library = await Library.temporary();
    addTearDown(library.dispose);
    const key = ValueKey('capture');
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: Theater(
          home: Lounge(
            catalog: catalog,
            library: library,
            html: '',
          ),
        ),
      ),
    );
    Future<void> save(String name) async {
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await t.pumpAndSettle();
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
      await t.runAsync(() async {
        final image = await b.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('../.toolchain/$name.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    await save('discovery');
    await t.tap(find.text('详情'));
    await save('newdetail');
    await t.tap(find.text('返回片库'));
    await t.pumpAndSettle();
    for (final name in ['新剧日历', '排行榜']) {
      await t.tap(find.text(name).first);
      await save(name == '新剧日历' ? 'calendar' : 'ranking');
    }
    for (final i in [2, 3]) {
      await t.tap(find.byKey(ValueKey('action-$i')));
      await save(i == 2 ? 'search' : 'settings');
    }
    await t.tap(find.text('发现'));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(750, 404);
    await save('scaled');
  });
}
