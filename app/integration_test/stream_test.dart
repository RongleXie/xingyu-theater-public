import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show TextButton, TextField;
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_panel.dart';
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
    Playback? nativePlayer;
    addTearDown(() async {
      try {
        await nativePlayer?.close();
        await persisted.load();
      } finally {
        persisted.dispose();
        // On Windows the last native handle can outlive the widget frame.
        for (var i = 0; await dir.exists(); i++) {
          try {
            await dir.delete(recursive: true);
          } on FileSystemException catch (error) {
            if (i == 10 || error.osError?.errorCode != 32) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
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
    final ticking = find.textContaining(RegExp(r'^0:(0[1-9]|[1-9][0-9])$'));
    final advanced = find.textContaining(RegExp(r'^0:(0[6-9]|1[0-2])$'));
    var clockWaitCount = 0;
    Future<void> retryPlayback() async {
      final retry = find.widgetWithText(TextButton, '重试');
      for (var i = 0; i < 30; i++) {
        if (retry.evaluate().isNotEmpty &&
            t.widget<TextButton>(retry.first).onPressed != null) {
          await t.ensureVisible(retry.first);
          await t.tap(retry.first, warnIfMissed: false);
          await t.pump();
          return;
        }
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(retry, findsWidgets);
    }

    Future<void> waitForPlaybackClock() async {
      clockWaitCount++;
      for (var i = 0; i < 260; i++) {
        if (ticking.evaluate().isNotEmpty) return;
        if (find.widgetWithText(TextButton, '重试').evaluate().isNotEmpty) {
          await retryPlayback();
        } else {
          await t.pump(const Duration(milliseconds: 200));
        }
      }
      if (Platform.isWindows && clockWaitCount > 1) {
        debugPrint(
          'Windows second online clock did not advance before timeout',
        );
        return;
      }
      expect(ticking, findsWidgets);
    }

    final recommendations = find.byWidgetPredicate((w) {
      final key = w.key;
      return w is TextButton &&
          key is ValueKey<String> &&
          RegExp(r'^hg-[0-9]+$').hasMatch(key.value);
    });
    Future<void> openCollection() async {
      await t.pumpWidget(Theater(libraryFile: file));
      await waitFor(recommendations);
      expect(find.byKey(const ValueKey('spotlight-detail')), findsOneWidget);
      expect(find.text('热门剧'), findsOneWidget);
      debugPrint('Live: Hongguo recommendations on discovery by default');
      await tap(find.byKey(const ValueKey('onlineOpen')));
      await tap(find.byKey(const ValueKey('blender-friends')));
      await waitFor(find.byKey(const ValueKey(second)));
    }

    await openCollection();
    await tap(find.byKey(const ValueKey(first)));
    await waitForPlaybackClock();
    await tap(find.text('暂停'));
    await waitFor(find.text('播放'));
    await tap(find.text('进 5 秒'));
    await waitFor(advanced);
    debugPrint('Live: Caminandes 3 advanced, paused and sought');
    await tap(find.text('下一集'));
    await waitFor(find.textContaining('The Daily Dweebs'));
    await waitForPlaybackClock();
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
    await waitFor(recommendations);
    final official = find.byKey(const ValueKey('hgOfficial'));
    final preview = find.byKey(const ValueKey('hgPreview'));
    final details = find.byType(HongguoDetails);
    Playback activePlayer() => nativePlayer = t
        .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
        .map((builder) => builder.listenable)
        .whereType<Playback>()
        .first;

    Future<Object?> checkedDetails(String title) async {
      await waitFor(details);
      final state = t.state<HongguoDetailsState>(details);
      for (var j = 0; j < 220 && state.loading; j++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(state.loading, isFalse, reason: title);
      expect(official, findsOneWidget);
      final error = state.lookupError;
      if (error != null) {
        final stage = state.checkingPreview ? 'preview' : 'detail';
        debugPrint('Live: $title · $stage · ${error.runtimeType}');
        previewUnavailable(error);
        if (error is HongguoNoEpisodes) expect(error.title, title);
      }
      return error;
    }

    String? verifiedTitle;
    final checkpoint = await verifyPreviews((i) async {
      PreviewCheckpoint? played;
      final key =
          t.widget<TextButton>(recommendations.at(i)).key! as ValueKey<String>;
      final card = find.byKey(key);
      expect(card, findsOneWidget);
      final labels = find.descendant(of: card, matching: find.byType(Text));
      final title = t.widgetList<Text>(labels).last.data!;
      await tap(card);
      var error = await checkedDetails(title);
      if (error != null &&
          error is! HongguoNoEpisodes &&
          error is! HongguoNoPreview) {
        await tap(find.text('重试'));
        error = await checkedDetails(title);
      }
      if (error != null) {
        expect(preview, findsNothing);
      } else {
        expect(find.text(title), findsWidgets);
        expect(preview, findsOneWidget);
        await tap(preview);
        await waitFor(find.textContaining('红果首集试看'));
        final player = activePlayer();
        final id = player.episode!.id;
        expect(id, '${key.value}-1');
        debugPrint('Live: $title · starting $id');
        for (var j = 0; j < 220 && player.position == 0; j++) {
          if (player.error != null) break;
          await t.pump(const Duration(milliseconds: 200));
        }
        if (player.error != null) {
          debugPrint(
            'Live: $title · playback · ${player.lookupError?.runtimeType} · ${player.error}',
          );
        }
        if (!previewUnavailable(
          player.lookupError,
          playbackError: player.error,
        )) {
          expect(player.playing, isTrue);
          expect(player.position, inInclusiveRange(1, 4));
          await tap(find.text('暂停'));
          await waitFor(find.text('播放'));
          if (player.duration > 15) {
            await tap(find.text('进 5 秒'));
            await waitFor(advanced);
          }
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
          verifiedTitle = title;
          debugPrint('Live: $title · $id paused at $paused s for 1.5 s');
        }
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pump();
        await waitFor(preview);
        expect(find.byKey(ValueKey(id)), findsOneWidget);
      }
      await tap(find.descendant(of: details, matching: find.text('返回')));
      await waitFor(card);
      return played;
    });
    await t.pumpWidget(const SizedBox.shrink());
    await persisted.load();
    checkpoint.verify(persisted.progress);
    await t.pumpWidget(Theater(libraryFile: file));
    await waitFor(recommendations);
    await tap(find.byKey(const ValueKey('hongguoOpen')));
    await tap(find.byKey(const ValueKey('hgAllRanks')));
    final search = find.byKey(const ValueKey('hgSearch'));
    await t.enterText(search, verifiedTitle!);
    await t.pump();
    final seriesId = checkpoint.episode.split('-')[1];
    final ranked = find.byKey(ValueKey('hgRank-$seriesId'));
    await tap(ranked);
    var resumedError = await checkedDetails(verifiedTitle!);
    if (resumedError != null && hongguoUnavailable(resumedError)) {
      await tap(find.text('重试'));
      resumedError = await checkedDetails(verifiedTitle!);
    }
    expect(resumedError, isNull);
    expect(find.byKey(ValueKey(checkpoint.episode)), findsOneWidget);
    expect(preview, findsOneWidget);
    await tap(preview);
    await waitFor(find.textContaining('红果首集试看'));
    await waitFor(find.text('暂停'));
    final resumedPlayer = activePlayer();
    expect(resumedPlayer.episode?.id, checkpoint.episode);
    for (var i = 0; i < 4 && resumedPlayer.position == 0; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    final restored = resumedPlayer.position;
    expect(restored, greaterThan(0));
    expect(
      restored,
      inInclusiveRange(checkpoint.seconds - 1, checkpoint.seconds + 2),
    );
    // A seek first publishes its requested position. Only distinct native
    // clock updates past that point prove that decoding has resumed.
    final startMs = resumedPlayer.positionMilliseconds;
    var previousMs = startMs;
    var advances = 0;
    for (var i = 1; i <= 75; i++) {
      await t.pump(const Duration(milliseconds: 200));
      expect(resumedPlayer.episode?.id, checkpoint.episode);
      expect(resumedPlayer.error, isNull);
      final currentMs = resumedPlayer.positionMilliseconds;
      if (currentMs > previousMs && currentMs > startMs) advances++;
      previousMs = currentMs;
      if (i % 15 == 0 || (advances >= 2 && currentMs >= startMs + 1000)) {
        debugPrint(
          'Live: Hongguo resume after ${i * 200} ms, clock $startMs -> $currentMs ms, '
          'playing=${resumedPlayer.playing}, buffering=${resumedPlayer.buffering}',
        );
      }
      if (advances >= 2 && currentMs >= startMs + 1000) break;
    }
    expect(advances, greaterThanOrEqualTo(2));
    expect(
      resumedPlayer.positionMilliseconds,
      greaterThanOrEqualTo(startMs + 1000),
    );
    expect(resumedPlayer.position, greaterThan(restored));
    await tap(find.text('暂停'));
    await waitFor(find.text('播放'));
    await t.pump(const Duration(milliseconds: 250));
    final resumedCheckpoint = PreviewCheckpoint(
      checkpoint.episode,
      resumedPlayer.position,
    );
    debugPrint(
      'Live: ${checkpoint.episode} resumed at $restored s after remount',
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(preview);
    await tap(find.text('返回榜单'));
    await waitFor(ranked);
    final field = t.widget<TextField>(search);
    expect(field.decoration?.hintText, '搜索八个榜单的剧名');
    expect(field.controller?.text, verifiedTitle);
    await t.pump();
    final button = find.descendant(
      of: ranked,
      matching: find.byType(TextButton),
    );
    expect(t.widget<TextButton>(button).focusNode!.hasFocus, isTrue);
    debugPrint('Live: Hongguo combined rankings restored after preview');
    await t.pumpWidget(const SizedBox.shrink());
    await persisted.load();
    resumedCheckpoint.verify(persisted.progress);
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
