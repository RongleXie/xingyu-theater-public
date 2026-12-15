import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/online.dart';

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  for (final size in const [
    Size(1264, 681),
    Size(1280, 720),
    Size(1920, 1080),
  ]) {
    testWidgets('home geometry and source focus at $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        Theater(
          home: Lounge(
            catalog: catalog,
            library: Library(File('unused-home.json')),
            html: '',
            source: BlenderSource(
              fetch: (_) async => throw const SocketException('offline'),
            ),
            hongguo: HongguoSource(
              fetch: (_) async => throw const SocketException('offline'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      Finder item(String id) => find.byKey(ValueKey(id));
      Rect bounds(String id) => t.getRect(item(id));
      bool focused(String id) {
        final label = find.descendant(
          of: item(id),
          matching: find.byType(Text),
        );
        return Focus.of(t.element(label.first)).hasFocus;
      }

      Future<void> press(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }

      final scale = size.width / 1264;
      final banner = bounds('spotlight');
      expect(banner.left / scale, closeTo(60.5, 2));
      expect(banner.top / scale, closeTo(121, 2));
      expect(banner.width / scale, closeTo(1143, 2));
      expect(banner.height / scale, closeTo(246, 2));
      final last = bounds('lantern');
      expect(last.top / scale, closeTo(433, 2));
      expect(last.bottom, lessThanOrEqualTo(size.height));
      expect(bounds('onlineOpen').right, closeTo(last.right, .1));
      expect(bounds('hongguoOpen').right, lessThan(bounds('onlineOpen').left));
      expect(bounds('hongguoOpen').left, greaterThan(banner.center.dx));

      expect(focused('spotlight-detail'), isTrue);
      await press(LogicalKeyboardKey.arrowUp);
      expect(
        FocusManager.instance.primaryFocus!.rect.bottom,
        lessThan(banner.top),
      );
      await press(LogicalKeyboardKey.arrowDown);
      // The top-left remote button aligns with Play, not Details.
      expect(focused('spotlight-play') || focused('spotlight-detail'), isTrue);
      await press(LogicalKeyboardKey.arrowDown);
      expect(focused('tide') || focused('train'), isTrue);
      for (var i = 0; i < 5 && !focused('lantern'); i++) {
        await press(LogicalKeyboardKey.arrowRight);
      }
      expect(focused('lantern'), isTrue);
      await press(LogicalKeyboardKey.arrowUp);
      for (final id in ['onlineOpen', 'hongguoOpen']) {
        if (id == 'hongguoOpen') await press(LogicalKeyboardKey.arrowLeft);
        expect(focused(id), isTrue);
        await press(LogicalKeyboardKey.enter);
        expect(item('spotlight'), findsNothing);
        await press(LogicalKeyboardKey.escape);
        expect(focused(id), isTrue);
        expect(item(id).hitTestable(), findsOneWidget);
      }
    });
  }
}
