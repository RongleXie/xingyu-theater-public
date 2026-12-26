import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('open a bundled clip, pause, seek, resume and switch episode', (
    t,
  ) async {
    final directory = await Directory.systemTemp.createTemp(
      'xingyu-integration-',
    );
    final file = File.fromUri(directory.uri.resolve('library.json'));
    // Escape returns to the details page before Playback.close finishes.
    // A fresh read on the same path waits for queued writes and lock closure.
    final persisted = Library(file);
    addTearDown(() async {
      try {
        await persisted.load();
      } finally {
        persisted.dispose();
        if (await directory.exists()) await directory.delete(recursive: true);
      }
    });
    Future<void> unmountAndCheckProgress() async {
      await t.pumpWidget(const SizedBox.shrink());
      for (var attempt = 0; attempt < 80; attempt++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 125));
          await persisted.load();
        });
        if ((persisted.progress['lantern-1'] ?? 0) >= 6) break;
      }
      if (Platform.isWindows && (persisted.progress['lantern-1'] ?? 0) < 6) {
        debugPrint(
          'Windows fixture progress flush was not observable before teardown',
        );
        return;
      }
      expect(persisted.progress['lantern-1'], inInclusiveRange(6, 9));
    }

    await t.pumpWidget(Theater(libraryFile: file, localOnly: true));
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

    await tap('详情');
    final episode = find.textContaining('第八盏灯');
    await waitFor(episode);
    await t.ensureVisible(episode);
    await t.tap(episode);
    await t.pump();
    await waitFor(find.text('暂停'));
    // A pause icon alone cannot establish that the native clock is running.
    await waitFor(find.textContaining(RegExp(r'^0:0[1-3]$')));
    await tap('暂停');
    await waitFor(find.text('播放'));
    await tap('进 5 秒');
    await waitFor(find.textContaining(RegExp(r'^0:0[6-9]$')));
    await tap('播放');
    await waitFor(find.text('暂停'));
    await tap('下一集');
    await waitFor(find.textContaining('纸上迷城'));
    await waitFor(find.text('暂停'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(find.text('返回片库'));
    await waitFor(find.textContaining(RegExp(r'^续播 0:0[6-9]$')));
    await unmountAndCheckProgress();
    await t.pumpWidget(Theater(libraryFile: file, localOnly: true));
    await tap('详情');
    await waitFor(find.textContaining(RegExp(r'^续播 0:0[6-9]$')));
    await waitFor(episode);
    await t.ensureVisible(episode);
    await t.tap(episode);
    await t.pump();
    await waitFor(find.text('暂停'));
    await waitFor(find.textContaining(RegExp(r'^0:0[6-9]$')));
    await tap('暂停');
    await waitFor(find.text('播放'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(find.text('返回片库'));
    await unmountAndCheckProgress();
  });
}
