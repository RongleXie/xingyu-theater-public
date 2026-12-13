import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:xingyu/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('open a bundled clip, pause, seek, resume and switch episode', (
    t,
  ) async {
    await t.pumpWidget(const Theater());
    Future<void> waitFor(Finder target) async {
      for (int i = 0; i < 150 && target.evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      expect(
        target,
        findsWidgets,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(" / "),
      );
    }

    Future<void> tap(String label) async {
      final target = find.text(label);
      await waitFor(target);
      await t.ensureVisible(target.first);
      await t.tap(target.first);
      await t.pump();
    }

    await tap('查看剧集');
    final episode = find.textContaining('消失的邮戳');
    await waitFor(episode);
    await t.ensureVisible(episode);
    await t.tap(episode);
    await t.pump();
    await waitFor(find.text('暂停'));
    await tap('暂停');
    await waitFor(find.text('播放'));
    await tap('进 5 秒');
    await waitFor(find.textContaining(RegExp(r'^0:0[5-9]$')));
    await tap('播放');
    await waitFor(find.text('暂停'));
    await tap('下一集');
    await waitFor(find.textContaining('退潮线'));
    await waitFor(find.text('暂停'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(find.text('返回片库'));
  });
}
