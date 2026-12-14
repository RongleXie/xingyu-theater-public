import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/main.dart';

void main() {
  for (final n in [3, 79, 1000]) {
    testWidgets('episode list size $n', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1264, 681);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final data = jsonDecode(File('assets/catalog.json').readAsStringSync());
      final show = (data['items'] as List).firstWhere(
        (item) => item['id'] == 'lantern',
      );
      show['episodes'] = [
        for (int i = 1; i <= n; i++)
          {
            'id': 'lantern-$i',
            'title': '第八盏灯',
            'asset': 'assets/media/dawn.mp4',
          },
      ];
      final c = Catalog.parse(jsonEncode(data));
      final l = Library(File('unused-review.json'));
      await t.pumpWidget(
        Theater(
          home: Lounge(catalog: c, library: l, html: ''),
        ),
      );
      await t.pumpAndSettle();
      final watch = Stopwatch()..start();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      watch.stop();
      final count = find.textContaining('第八盏灯').evaluate().length;
      debugPrint(
        'episodes=$n mounted=$count elapsedMs=${watch.elapsedMilliseconds}',
      );
      expect(count, n == 3 ? equals(3) : inInclusiveRange(3, 60));
      Future<void> checkFocus(int index) async {
        final button = find.byKey(ValueKey('lantern-$index'));
        expect(t.widget<TextButton>(button).focusNode!.hasFocus, isTrue);
        final bounds = t.getRect(button);
        expect(bounds.top, greaterThanOrEqualTo(-.1));
        expect(bounds.bottom, lessThanOrEqualTo(681.1));
      }

      await checkFocus(1);
      if (n > 3) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pumpAndSettle();
        await checkFocus(4);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.end);
      await t.pumpAndSettle();
      await checkFocus(n);
      await t.sendKeyEvent(LogicalKeyboardKey.home);
      await t.pumpAndSettle();
      await checkFocus(1);
      expect(t.takeException(), isNull);
    });
  }
}
