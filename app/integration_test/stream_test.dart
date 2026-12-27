import 'dart:async';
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
      expect(target, findsWidgets);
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
    final advanced = find.textContaining(RegExp(r'^0:(0[6-9]|1[0-2])$'));
    Playback activePlayer() => nativePlayer = t
        .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
        .map((builder) => builder.listenable)
        .whereType<Playback>()
        .first;

    String status(Playback player) =>
        '${player.episode?.id} phase=${player.phase} '
        'clock=${player.positionMilliseconds} ms buffering=${player.buffering} '
        'lookup=${player.lookupError?.runtimeType}';

    Future<Playback> waitForPlaying(
      String id, {
      bool retryLookup = false,
    }) async {
      final player = activePlayer();
      for (var i = 0; i < 220; i++) {
        expect(player.episode?.id, id);
        if (player.error != null) {
          final failure = player.lookupError;
          if (!retryLookup ||
              !(failure is TimeoutException ||
                  failure is SocketException ||
                  failure is HandshakeException)) {
            fail('Playback failed: ${status(player)}');
          }
          retryLookup = false;
          debugPrint('Live: retrying lookup once: ${status(player)}');
          final retry = find.byKey(const ValueKey('retryPlayback'));
          final generation = player.generation;
          await t.pump();
          expect(retry, findsOneWidget);
          await tap(retry);
          expect(player.generation, generation + 1);
          continue;
        }
        if (!player.loading && player.playing) return player;
        await t.pump(const Duration(milliseconds: 200));
      }
      fail('Playback did not start: ${status(player)}');
    }

    // A seek can publish the target before decoding starts. Require two
    // distinct increases on this episode and a full second of native time.
    Future<void> requireAdvance(
      Playback player,
      String id, {
      int samples = 75,
    }) async {
      final generation = player.generation;
      final startMs = player.positionMilliseconds;
      var highMs = startMs;
      var advances = 0;
      for (var i = 1; i <= samples; i++) {
        await t.pump(const Duration(milliseconds: 200));
        expect(player.episode?.id, id);
        expect(player.generation, generation);
        expect(player.error, isNull, reason: status(player));
        final currentMs = player.positionMilliseconds;
        if (currentMs > highMs) {
          highMs = currentMs;
          advances++;
        }
        final advanced = advances >= 2 && currentMs >= startMs + 1000;
        if (i % 15 == 0 || advanced) {
          debugPrint(
            'Live: from $startMs ms after ${i * 200} ms: ${status(player)}',
          );
        }
        if (advanced && player.playing) return;
      }
      fail(
        'Clock stalled from $startMs ms, $advances advances: ${status(player)}',
      );
    }

    Future<void> pause(Playback player) async {
      // Long buffering can leave the overlay hidden even after time advances.
      if (find.byKey(const ValueKey('playToggle')).evaluate().isEmpty) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await t.pump();
      }
      expect(player.error, isNull, reason: status(player));
      await tap(find.text('暂停'));
      await waitFor(find.text('播放'));
      expect(player.phase, 'paused');
      final seconds = player.position;
      expect(seconds, greaterThan(0));
      final clock =
          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
      expect(find.text(clock), findsOneWidget);
    }

    Future<void> unmountAndRead() async {
      await t.pumpWidget(const SizedBox.shrink());
      // Closing can enqueue a final write after the in-flight checkpoint.
      await persisted.flush();
      await persisted.load();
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
    final firstPlayer = await waitForPlaying(first, retryLookup: true);
    await requireAdvance(firstPlayer, first);
    await pause(firstPlayer);
    await tap(find.text('进 5 秒'));
    await waitFor(advanced);
    debugPrint('Live: Caminandes 3 advanced, paused and sought');
    final switching = Stopwatch()..start();
    await tap(find.text('下一集'));
    await waitFor(find.textContaining('The Daily Dweebs'));
    debugPrint(
      'Live: selected second episode after ${switching.elapsedMilliseconds} ms',
    );
    final secondPlayer = await waitForPlaying(second, retryLookup: true);
    await requireAdvance(secondPlayer, second);
    debugPrint(
      'Live: second clock advanced after ${switching.elapsedMilliseconds} ms',
    );
    await pause(secondPlayer);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await waitFor(find.byKey(const ValueKey(first)));
    // Discard both the existing playback session and the in-memory catalog.
    await unmountAndRead();
    expect(persisted.progress[first], inInclusiveRange(6, 12));
    expect(persisted.progress[second], greaterThan(0));
    final saved = persisted.progress[first]!;
    await openCollection();
    await tap(find.byKey(const ValueKey(first)));
    final remounted = await waitForPlaying(first, retryLookup: true);
    // Do not wait six seconds for a new stream starting at zero to catch up.
    for (var i = 0; i < 10 && remounted.position == 0; i++) {
      await t.pump(const Duration(milliseconds: 200));
      expect(remounted.error, isNull, reason: status(remounted));
    }
    final resumed = remounted.position;
    expect(resumed, inInclusiveRange(saved - 1, saved + 3));
    await requireAdvance(remounted, first, samples: 15);
    expect(remounted.position, greaterThan(resumed));
    debugPrint(
      'Live: remounted, saved $saved s, resumed $resumed s and advanced',
    );
    await pause(remounted);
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
        for (
          var j = 0;
          j < 220 && (player.loading || player.position == 0);
          j++
        ) {
          if (player.error != null) break;
          await t.pump(const Duration(milliseconds: 200));
          expect(player.episode?.id, id);
        }
        if (player.error != null) {
          debugPrint('Live: $title · playback · ${status(player)}');
        }
        if (!previewUnavailable(
          player.lookupError,
          playbackError: player.error,
        )) {
          expect(player.playing, isTrue);
          expect(player.position, inInclusiveRange(1, 4));
          await requireAdvance(player, id);
          await pause(player);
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
    await unmountAndRead();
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
    final resumedPlayer = await waitForPlaying(checkpoint.episode);
    for (var i = 0; i < 4 && resumedPlayer.position == 0; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    final restored = resumedPlayer.position;
    expect(restored, greaterThan(0));
    expect(
      restored,
      inInclusiveRange(checkpoint.seconds - 1, checkpoint.seconds + 2),
    );
    await requireAdvance(resumedPlayer, checkpoint.episode);
    expect(resumedPlayer.position, greaterThan(restored));
    await pause(resumedPlayer);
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
    await unmountAndRead();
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
