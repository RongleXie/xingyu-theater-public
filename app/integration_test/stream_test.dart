import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show TextButton, TextField;
import 'package:xingyu/catalog.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_panel.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';

import 'preview_probe.dart';
import 'support/playback_evidence.dart';

// Deliberately separate from the offline suite. Both the catalog and the
// native video backend must communicate with the production content source.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('live collection, network seek, next and resume', (t) async {
    final evidence = await NativePlaybackRecorder.load(
      NativeEvidenceSuite.streamPlayback,
    );
    Playback? nativePlayer;
    NativePlaybackAttempt? currentAttempt;
    var passed = false;
    var scenario = NativeEvidenceScenario.blender;
    try {
      final dir = await Directory.systemTemp.createTemp('xingyu-stream-');
      final file = File.fromUri(dir.uri.resolve('library.json'));
      final persisted = Library(file);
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
          target.evaluate().isNotEmpty,
          isTrue,
          reason: 'Required control',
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
      final advanced = find.textContaining(RegExp(r'^0:(0[6-9]|1[0-2])$'));
      Playback activePlayer() => nativePlayer = t
          .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
          .map((builder) => builder.listenable)
          .whereType<Playback>()
          .first;

      Future<Playback> waitForPlaying(
        String id, {
        bool retryLookup = false,
        NativeEvidenceAction action = NativeEvidenceAction.start,
        int? checkpointSeconds,
      }) async {
        if (scenario == NativeEvidenceScenario.blender) {
          currentAttempt?.finish(NativeEvidenceOutcome.passed);
          currentAttempt = evidence.beginAttempt(
            scenario,
            parent: currentAttempt,
            action: action,
            checkpointSeconds: checkpointSeconds,
          );
        }
        final player = activePlayer();
        evidence.observe(currentAttempt!, player);
        for (var i = 0; i < 220; i++) {
          expect(player.episode?.id == id, isTrue);
          if (player.error != null) {
            final failure = player.lookupError;
            if (!retryLookup ||
                !(failure is TimeoutException ||
                    failure is SocketException ||
                    failure is HandshakeException)) {
              fail('Playback failed');
            }
            retryLookup = false;
            currentAttempt!.finish(
              NativeEvidenceOutcome.unavailable,
              player: player,
            );
            currentAttempt = evidence.beginAttempt(
              scenario,
              parent: currentAttempt,
              action: NativeEvidenceAction.retryLookup,
              checkpointSeconds: checkpointSeconds,
            );
            final retry = find.byKey(const ValueKey('retryPlayback'));
            final generation = player.generation;
            await t.pump();
            expect(retry, findsOneWidget);
            await tap(retry);
            expect(player.generation, generation + 1);
            continue;
          }
          if (!player.loading && player.playing) {
            evidence.observe(currentAttempt!, player);
            return player;
          }
          await t.pump(const Duration(milliseconds: 200));
        }
        evidence.observe(currentAttempt!, player);
        fail('Playback did not start');
      }

      // A seek can publish the target before decoding starts. Require two
      // distinct increases on this episode and a full second of native time.
      Future<void> requireAdvance(
        Playback player,
        String id, {
        int samples = 75,
      }) async {
        final window = evidence.window(
          currentAttempt!,
          samples == 15
              ? NativeEvidenceWindowKind.resumeAdvance
              : NativeEvidenceWindowKind.advance,
        );
        try {
          var snapshot = window.sample(player);
          final generation = snapshot.generation;
          final backend = snapshot.backend;
          final startMs = snapshot.positionMs!;
          var highMs = startMs;
          var advances = 0;
          for (var i = 1; i <= samples; i++) {
            await t.pump(const Duration(milliseconds: 200));
            snapshot = window.sample(player);
            window.failure = NativeEvidenceFailure.episodeChanged;
            expect(player.episode?.id == id, isTrue);
            window.failure = NativeEvidenceFailure.generationChanged;
            expect(snapshot.generation, generation);
            expect(snapshot.backend, backend);
            window.failure = NativeEvidenceFailure.nativeError;
            expect(snapshot.phase == PlaybackEvidencePhase.failed, isFalse);
            final currentMs = snapshot.positionMs!;
            if (currentMs > highMs) {
              highMs = currentMs;
              advances++;
            }
            final advanced = advances >= 2 && currentMs >= startMs + 1000;
            if (advanced && snapshot.playing == true) {
              window.markPassed();
              return;
            }
          }
          window.failure = NativeEvidenceFailure.clockThreshold;
          fail('Native clock threshold failed');
        } finally {
          window.finish();
        }
      }

      Future<void> pause(Playback player) async {
        // Long buffering can leave the overlay hidden even after time advances.
        if (find.byKey(const ValueKey('playToggle')).evaluate().isEmpty) {
          await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await t.pump();
        }
        expect(player.error == null, isTrue);
        await tap(find.text('暂停'));
        await waitFor(find.text('播放'));
        final snapshot = evidence.observe(
          currentAttempt!,
          player,
          action: NativeEvidenceAction.pause,
        );
        expect(snapshot.phase, PlaybackEvidencePhase.paused);
        final seconds = snapshot.positionMs! ~/ 1000;
        expect(seconds, greaterThan(0));
        final clock =
            '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
        expect(find.text(clock), findsOneWidget);
      }

      Future<void> unmountAndRead() async {
        if (currentAttempt != null && nativePlayer != null) {
          evidence.observe(
            currentAttempt!,
            nativePlayer!,
            action: NativeEvidenceAction.unmount,
          );
        }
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
      evidence.observe(
        currentAttempt!,
        firstPlayer,
        action: NativeEvidenceAction.seek,
      );
      final switching = Stopwatch()..start();
      await tap(find.text('下一集'));
      await waitFor(find.textContaining('The Daily Dweebs'));
      debugPrint(
        'Live: selected second episode after ${switching.elapsedMilliseconds} ms',
      );
      final secondPlayer = await waitForPlaying(
        second,
        retryLookup: true,
        action: NativeEvidenceAction.switchEpisode,
      );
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
      final remounted = await waitForPlaying(
        first,
        retryLookup: true,
        action: NativeEvidenceAction.remount,
        checkpointSeconds: saved,
      );
      final firstReading = evidence.window(
        currentAttempt!,
        NativeEvidenceWindowKind.firstReading,
      );
      firstReading.failure = NativeEvidenceFailure.firstReading;
      late int resumed;
      try {
        var snapshot = firstReading.sample(remounted);
        // Do not wait six seconds for a new stream starting at zero to catch up.
        for (var i = 0; i < 10 && snapshot.positionMs! ~/ 1000 == 0; i++) {
          await t.pump(const Duration(milliseconds: 200));
          snapshot = firstReading.sample(remounted);
          expect(snapshot.phase == PlaybackEvidencePhase.failed, isFalse);
        }
        resumed = snapshot.positionMs! ~/ 1000;
        expect(resumed, inInclusiveRange(saved - 1, saved + 3));
        firstReading.markPassed();
      } finally {
        firstReading.finish();
      }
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
      currentAttempt!.finish(NativeEvidenceOutcome.passed);
      scenario = NativeEvidenceScenario.hongguo;
      final official = find.byKey(const ValueKey('hgOfficial'));
      final preview = find.byKey(const ValueKey('hgPreview'));
      final details = find.byType(HongguoDetails);
      Future<Object?> checkedDetails(String title) async {
        await waitFor(details);
        final state = t.state<HongguoDetailsState>(details);
        for (var j = 0; j < 220 && state.loading; j++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        expect(state.loading, isFalse);
        expect(official, findsOneWidget);
        final error = state.lookupError;
        if (error != null) {
          previewUnavailable(error);
          if (error is HongguoNoEpisodes) expect(error.title == title, isTrue);
        }
        return error;
      }

      String? verifiedTitle;
      final checkpoint = await verifyPreviews((i) async {
        currentAttempt = evidence.beginAttempt(
          scenario,
          candidate: i + 1,
          action: NativeEvidenceAction.detail,
        );
        PreviewCheckpoint? played;
        final key =
            t.widget<TextButton>(recommendations.at(i)).key!
                as ValueKey<String>;
        final card = find.byKey(key);
        expect(card.evaluate().length, 1, reason: 'Candidate card');
        final labels = find.descendant(of: card, matching: find.byType(Text));
        final title = t.widgetList<Text>(labels).last.data!;
        await tap(card);
        var error = await checkedDetails(title);
        if (error != null &&
            error is! HongguoNoEpisodes &&
            error is! HongguoNoPreview) {
          await tap(find.text('重试'));
          currentAttempt!.finish(NativeEvidenceOutcome.unavailable);
          currentAttempt = evidence.beginAttempt(
            scenario,
            parent: currentAttempt,
            action: NativeEvidenceAction.detailRetry,
          );
          error = await checkedDetails(title);
        }
        if (error != null) {
          expect(preview, findsNothing);
        } else {
          expect(find.text(title).evaluate().isNotEmpty, isTrue);
          expect(preview, findsOneWidget);
          await tap(preview);
          await waitFor(find.textContaining('红果首集试看'));
          final player = activePlayer();
          final id = player.episode!.id;
          expect(id == '${key.value}-1', isTrue);
          evidence.observe(currentAttempt!, player);
          // Startup retains its original wait and records boundary observations.
          for (
            var j = 0;
            j < 220 && (player.loading || player.position == 0);
            j++
          ) {
            if (player.error != null) break;
            await t.pump(const Duration(milliseconds: 200));
            expect(player.episode?.id == id, isTrue);
          }
          evidence.observe(currentAttempt!, player);
          final firstReading = evidence.window(
            currentAttempt!,
            NativeEvidenceWindowKind.firstReading,
          );
          firstReading.failure = NativeEvidenceFailure.firstReading;
          late bool unavailable;
          try {
            final initial = firstReading.sample(player);
            unavailable = previewUnavailable(
              player.lookupError,
              playbackError: player.error,
            );
            if (!unavailable) {
              expect(initial.playing, isTrue);
              expect(initial.positionMs! ~/ 1000, inInclusiveRange(1, 4));
              firstReading.markPassed();
            } else {
              firstReading.markUnavailable();
            }
          } finally {
            firstReading.finish();
          }
          if (!unavailable) {
            await requireAdvance(player, id);
            await pause(player);
            if (player.duration > 15) {
              await tap(find.text('进 5 秒'));
              await waitFor(advanced);
            }
            await t.pump(const Duration(milliseconds: 250));
            final paused = player.position;
            expect(paused, greaterThan(0));
            final pauseWindow = evidence.window(
              currentAttempt!,
              NativeEvidenceWindowKind.pause,
            );
            try {
              var pausedSnapshot = pauseWindow.sample(player);
              for (var sample = 0; sample < 6; sample++) {
                await t.pump(const Duration(milliseconds: 250));
                pausedSnapshot = pauseWindow.sample(player);
                expect(pausedSnapshot.phase, PlaybackEvidencePhase.paused);
                expect(player.episode?.id == id, isTrue);
                expect(pausedSnapshot.positionMs! ~/ 1000, paused);
              }
              pauseWindow.markPassed();
            } finally {
              pauseWindow.finish();
            }
            played = PreviewCheckpoint(id, paused);
            verifiedTitle = title;
            evidence.observe(
              currentAttempt!,
              player,
              action: NativeEvidenceAction.checkpoint,
              checkpointSeconds: paused,
            );
          }
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pump();
          await waitFor(preview);
          expect(find.byKey(ValueKey(id)).evaluate().length, 1);
        }
        await tap(find.descendant(of: details, matching: find.text('返回')));
        await waitFor(card);
        currentAttempt!.finish(
          played == null
              ? NativeEvidenceOutcome.unavailable
              : NativeEvidenceOutcome.passed,
          player: nativePlayer,
        );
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
      currentAttempt = evidence.beginAttempt(
        scenario,
        parent: currentAttempt,
        action: NativeEvidenceAction.remount,
        checkpointSeconds: checkpoint.seconds,
      );
      var resumedError = await checkedDetails(verifiedTitle!);
      if (resumedError != null && hongguoUnavailable(resumedError)) {
        await tap(find.text('重试'));
        currentAttempt!.finish(NativeEvidenceOutcome.unavailable);
        currentAttempt = evidence.beginAttempt(
          scenario,
          parent: currentAttempt,
          action: NativeEvidenceAction.detailRetry,
          checkpointSeconds: checkpoint.seconds,
        );
        resumedError = await checkedDetails(verifiedTitle!);
      }
      expect(resumedError == null, isTrue);
      expect(find.byKey(ValueKey(checkpoint.episode)).evaluate().length, 1);
      expect(preview, findsOneWidget);
      await tap(preview);
      await waitFor(find.textContaining('红果首集试看'));
      final resumedPlayer = await waitForPlaying(checkpoint.episode);
      final hongguoFirstReading = evidence.window(
        currentAttempt!,
        NativeEvidenceWindowKind.firstReading,
      );
      hongguoFirstReading.failure = NativeEvidenceFailure.firstReading;
      late int restored;
      try {
        var snapshot = hongguoFirstReading.sample(resumedPlayer);
        for (var i = 0; i < 4 && snapshot.positionMs! ~/ 1000 == 0; i++) {
          await t.pump(const Duration(milliseconds: 150));
          snapshot = hongguoFirstReading.sample(resumedPlayer);
        }
        restored = snapshot.positionMs! ~/ 1000;
        expect(restored, greaterThan(0));
        expect(
          restored,
          inInclusiveRange(checkpoint.seconds - 1, checkpoint.seconds + 2),
        );
        hongguoFirstReading.markPassed();
      } finally {
        hongguoFirstReading.finish();
      }
      await requireAdvance(resumedPlayer, checkpoint.episode);
      expect(resumedPlayer.position, greaterThan(restored));
      await pause(resumedPlayer);
      await t.pump(const Duration(milliseconds: 250));
      final resumedCheckpoint = PreviewCheckpoint(
        checkpoint.episode,
        resumedPlayer.position,
      );
      evidence.observe(
        currentAttempt!,
        resumedPlayer,
        action: NativeEvidenceAction.checkpoint,
        checkpointSeconds: resumedCheckpoint.seconds,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await waitFor(preview);
      await tap(find.text('返回榜单'));
      await waitFor(ranked);
      final field = t.widget<TextField>(search);
      expect(field.decoration?.hintText, '搜索八个榜单的剧名');
      expect(field.controller?.text == verifiedTitle, isTrue);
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
      expect((await file.readAsString()).contains('https://'), isFalse);
      debugPrint('Live: native streams and resume verified');
      passed = true;
    } finally {
      currentAttempt?.finish(
        passed ? NativeEvidenceOutcome.passed : NativeEvidenceOutcome.failed,
        player: nativePlayer,
      );
      evidence.complete(
        outcome: passed
            ? NativeEvidenceOutcome.passed
            : NativeEvidenceOutcome.failed,
        player: nativePlayer,
      );
    }
  });
}
