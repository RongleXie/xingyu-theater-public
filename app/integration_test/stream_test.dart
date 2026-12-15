import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';

import 'preview_probe.dart';

// Deliberately separate from the offline suite. Both the catalog and the
// native video backend must communicate with the production content source.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('live collection, network seek, next and resume', (t) async {
    final dir = await Directory.systemTemp.createTemp('xingyu-stream-');
    final file = File.fromUri(dir.uri.resolve('library.json'));
    final persisted = Library(file);
    addTearDown(() async {
      try {
        await persisted.load();
      } finally {
        persisted.dispose();
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });

    Future<void> waitFor(Finder target) async {
      for (var i = 0; i < 220 && target.evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(
        target,
        findsWidgets,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' / '),
      );
    }

    Future<void> tap(Finder target) async {
      await waitFor(target);
      await t.ensureVisible(target.first);
      await t.pump();
      await t.tap(target.first);
      await t.pump();
    }

    const first = 'blender-23f3ef79-15dc-44c5-aa45-cf92e78a4509';
    const second = 'blender-7b2eff2a-35f2-4403-9d88-d0dd6e4b5ba1';
    final ticking = find.textContaining(RegExp(r'^0:0[1-4]$'));
    final advanced = find.textContaining(RegExp(r'^0:(0[6-9]|1[0-2])$'));
    Future<void> openCollection() async {
      await t.pumpWidget(Theater(libraryFile: file));
      await tap(find.byKey(const ValueKey('onlineOpen')));
      await tap(find.byKey(const ValueKey('blender-friends')));
      await waitFor(find.byKey(const ValueKey(second)));
    }

    await openCollection();
    await tap(find.byKey(const ValueKey(first)));
    await waitFor(ticking);
    await tap(find.text('暂停'));
    await waitFor(find.text('播放'));
    await tap(find.text('进 5 秒'));
    await waitFor(advanced);
    debugPrint('Live: Caminandes 3 advanced, paused and sought');
    await tap(find.text('下一集'));
    await waitFor(find.textContaining('The Daily Dweebs'));
    await waitFor(ticking);
    await tap(find.text('暂停'));
    await waitFor(find.text('播放'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(find.byKey(const ValueKey(first)));
    // Discard both the existing playback session and the in-memory catalog.
    await t.pumpWidget(const SizedBox.shrink());
    await persisted.load();
    expect(persisted.progress[first], inInclusiveRange(6, 12));
    expect(persisted.progress[second], greaterThan(0));
    final saved = persisted.progress[first]!;
    await openCollection();
    await tap(find.byKey(const ValueKey(first)));
    await waitFor(find.text('暂停'));
    // Do not wait six seconds for a new stream starting at zero to catch up.
    final clock = find.textContaining(RegExp(r'^0:[0-9]{2}$'));
    int seconds() => int.parse(t.widget<Text>(clock.first).data!.substring(2));
    for (var i = 0; i < 10 && seconds() == 0; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final resumed = seconds();
    expect(resumed, inInclusiveRange(saved - 1, saved + 3));
    for (var i = 0; i < 15 && seconds() <= resumed; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(seconds(), greaterThan(resumed));
    debugPrint(
      'Live: remounted, saved $saved s, resumed $resumed s and advanced',
    );
    await tap(find.text('暂停'));
    await waitFor(find.text('播放'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(find.byKey(const ValueKey(first)));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await tap(find.text('返回发现'));
    await tap(find.byKey(const ValueKey('hongguoOpen')));
    await tap(find.byKey(const ValueKey('hgAllRanks')));
    final official = find.byKey(const ValueKey('hgOfficial'));
    final preview = find.byKey(const ValueKey('hgPreview'));
    final detailError = find.text('剧集加载失败');
    await waitFor(find.byKey(const ValueKey('hgCard-0')));
    final checkpoint = await verifyPreviews((i) async {
      PreviewCheckpoint? played;
      final card = find.byKey(ValueKey('hgCard-$i'));
      expect(card, findsOneWidget);
      final labels = find.descendant(of: card, matching: find.byType(Text));
      final title = t.widgetList<Text>(labels).last.data!;
      await tap(card);
      await waitFor(official);
      if (detailError.evaluate().isNotEmpty) {
        debugPrint('Live: $title · detail failed, retrying');
        await tap(find.text('重试'));
        await waitFor(official);
      }
      if (detailError.evaluate().isNotEmpty) {
        debugPrint('Live: $title · detail failed again');
      } else if (find.textContaining('暂无首集试看').evaluate().isNotEmpty) {
        expect(preview, findsNothing);
        debugPrint('Live: $title · no preview listed');
      } else {
        expect(preview, findsOneWidget);
        await tap(preview);
        await waitFor(find.textContaining('红果首集试看'));
        final player = t
            .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
            .map((builder) => builder.listenable)
            .whereType<Playback>()
            .first;
        final id = player.episode!.id;
        expect(id, matches(RegExp(r'^hg-[0-9]+-1$')));
        debugPrint('Live: $title · starting $id');
        for (var j = 0; j < 220 && player.position == 0; j++) {
          if (player.error != null) break;
          await t.pump(const Duration(milliseconds: 200));
        }
        if (previewUnavailable(player.error)) {
          debugPrint('Live: $title · ${player.error}');
        } else {
          expect(player.playing, isTrue);
          expect(player.position, inInclusiveRange(1, 4));
          await tap(find.text('暂停'));
          await waitFor(find.text('播放'));
          await t.pump(const Duration(milliseconds: 250));
          final paused = player.position;
          expect(paused, greaterThan(0));
          for (var sample = 0; sample < 6; sample++) {
            await t.pump(const Duration(milliseconds: 250));
            expect(player.phase, 'paused');
            expect(player.episode?.id, id);
            expect(player.position, paused);
          }
          played = PreviewCheckpoint(id, paused);
          debugPrint('Live: $title · $id paused at $paused s for 1.5 s');
        }
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pump();
        await waitFor(preview);
        expect(find.byKey(ValueKey(id)), findsOneWidget);
      }
      await tap(find.text('返回榜单'));
      await waitFor(card);
      expect(find.text('搜索八个榜单的剧名'), findsOneWidget);
      return played;
    });
    debugPrint('Live: Hongguo combined rankings restored after preview');
    await t.pumpWidget(const SizedBox.shrink());
    await persisted.load();
    checkpoint.verify(persisted.progress);
    debugPrint(
      'Live: Hongguo official preview advanced and returned to details',
    );
    expect(persisted.progress[first], greaterThanOrEqualTo(6));
    expect(await file.readAsString(), isNot(contains('https://')));
    debugPrint(
      'Live: two native streams and resume verified ${persisted.progress}',
    );
  });
}
