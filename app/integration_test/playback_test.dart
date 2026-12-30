import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';

import 'relay_playback.dart';
import 'support/playback_evidence.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('open a bundled clip, pause, seek, resume and switch episode', (
    t,
  ) async {
    final evidence = await NativePlaybackRecorder.load(
      NativeEvidenceSuite.localPlayback,
    );
    Playback? nativePlayer;
    NativePlaybackAttempt? currentAttempt;
    var passed = false;
    try {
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
      const first = 'lantern-1';
      String clock(int seconds) => '0:${seconds.toString().padLeft(2, '0')}';

      Future<void> checkSaved(String stage, int displayed) async {
        await persisted.flush();
        await persisted.load();
        final saved = persisted.progress[first];
        if (currentAttempt != null && nativePlayer != null) {
          evidence.observe(
            currentAttempt!,
            nativePlayer!,
            action: NativeEvidenceAction.checkpoint,
            checkpointSeconds: saved,
          );
        }
        expect(saved, displayed, reason: stage);
      }

      Future<void> unmountAndCheckProgress(int displayed) async {
        if (currentAttempt != null && nativePlayer != null) {
          evidence.observe(
            currentAttempt!,
            nativePlayer!,
            action: NativeEvidenceAction.unmount,
          );
        }
        await t.pumpWidget(const SizedBox.shrink());
        await checkSaved('after unmount', displayed);
      }

      await t.pumpWidget(Theater(libraryFile: file, localOnly: true));
      Future<void> waitFor(Finder target) async {
        for (int i = 0; i < 150 && target.evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 150));
        }
        expect(
          target.evaluate().isNotEmpty,
          isTrue,
          reason: 'Required control',
        );
      }

      Future<void> tap(String label) async {
        final target = find.text(label);
        await waitFor(target);
        await t.ensureVisible(target.first);
        await t.tap(target.first);
        await t.pump();
      }

      Future<Playback> playing(
        String id, {
        NativeEvidenceAction action = NativeEvidenceAction.start,
        int? checkpointSeconds,
      }) async {
        currentAttempt?.finish(NativeEvidenceOutcome.passed);
        currentAttempt = evidence.beginAttempt(
          NativeEvidenceScenario.local,
          parent: currentAttempt,
          action: action,
          checkpointSeconds: checkpointSeconds,
        );
        final player = nativePlayer = t
            .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
            .map((builder) => builder.listenable)
            .whereType<Playback>()
            .first;
        evidence.observe(currentAttempt!, player);
        // The controller can report playing before the session owns progress.
        // Wait for the session before testing persisted controls.
        for (var i = 0; i < 150 && player.phase != 'playing'; i++) {
          expect(player.episode?.id == id, isTrue);
          expect(player.error == null, isTrue);
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(player.episode?.id == id, isTrue);
        expect(player.phase, 'playing');
        expect(player.temporaryNotice, isNull);
        await waitFor(find.text('暂停'));
        evidence.observe(currentAttempt!, player);
        return player;
      }

      Future<int> checkPaused(Playback player, {int? seekTarget}) async {
        final library = t.widget<Lounge>(find.byType(Lounge)).library;
        final window = evidence.window(
          currentAttempt!,
          NativeEvidenceWindowKind.pause,
        );
        window.failure = NativeEvidenceFailure.checkpoint;
        try {
          var snapshot = window.sample(player);
          // A pause icon or seek target can appear before the write is queued.
          for (var i = 0; i < 60; i++) {
            expect(player.episode?.id == first, isTrue);
            expect(player.error == null, isTrue);
            expect(player.saveError == null, isTrue);
            final seconds = snapshot.positionMs! ~/ 1000;
            if (snapshot.phase == PlaybackEvidencePhase.paused &&
                (seekTarget == null || seconds == seekTarget) &&
                library.progress[first] == seconds &&
                !player.canRetrySave) {
              break;
            }
            await t.pump(const Duration(milliseconds: 50));
            snapshot = window.sample(player);
          }
          final seconds = snapshot.positionMs! ~/ 1000;
          expect(snapshot.phase, PlaybackEvidencePhase.paused);
          if (seekTarget != null) expect(seconds, seekTarget);
          expect(seconds, inInclusiveRange(1, player.duration - 1));
          expect(library.progress[first], seconds);
          expect(player.canRetrySave, isFalse);
          expect(find.text('播放'), findsOneWidget);
          expect(find.text(clock(seconds)), findsOneWidget);
          await checkSaved(
            seekTarget == null ? 'paused' : 'after seek',
            seconds,
          );
          window.markPassed();
          return seconds;
        } finally {
          window.finish();
        }
      }

      await tap('详情');
      final episode = find.textContaining('第八盏灯');
      await waitFor(episode);
      await t.ensureVisible(episode);
      await t.tap(episode);
      await t.pump();
      final player = await playing(first);
      // A pause icon alone cannot establish that the native clock is running.
      await waitFor(find.textContaining(RegExp(r'^0:0[1-3]$')));
      evidence.observe(currentAttempt!, player);
      await tap('暂停');
      final paused = await checkPaused(player);
      expect(paused, inInclusiveRange(1, 3));
      await tap('进 5 秒');
      await waitFor(find.text(clock(paused + 5)));
      await checkPaused(player, seekTarget: paused + 5);
      await tap('播放');
      await playing(first, action: NativeEvidenceAction.resume);
      await tap('下一集');
      await waitFor(find.textContaining('纸上迷城'));
      await playing('lantern-2', action: NativeEvidenceAction.switchEpisode);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await waitFor(find.text('返回片库'));
      final saved = t
          .widget<Lounge>(find.byType(Lounge))
          .library
          .progress[first]!;
      expect(saved, inInclusiveRange(paused + 5, 9));
      await waitFor(find.text('续播 ${clock(saved)}'));
      await unmountAndCheckProgress(saved);
      await t.pumpWidget(Theater(libraryFile: file, localOnly: true));
      await tap('详情');
      await waitFor(find.text('续播 ${clock(saved)}'));
      await waitFor(episode);
      await t.ensureVisible(episode);
      await t.tap(episode);
      await t.pump();
      final resumed = await playing(
        first,
        action: NativeEvidenceAction.remount,
        checkpointSeconds: saved,
      );
      final resumeWindow = evidence.window(
        currentAttempt!,
        NativeEvidenceWindowKind.resumeAdvance,
      );
      resumeWindow.failure = NativeEvidenceFailure.firstReading;
      try {
        var snapshot = resumeWindow.sample(resumed);
        final startMs = snapshot.positionMs!;
        final savedMs = saved * 1000;
        expect(startMs, inInclusiveRange(savedMs - 250, savedMs + 1000));
        final generation = snapshot.generation;
        final backend = snapshot.backend;
        var highMs = startMs > savedMs ? startMs : savedMs;
        var advances = 0;
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 100));
          snapshot = resumeWindow.sample(resumed);
          resumeWindow.failure = NativeEvidenceFailure.episodeChanged;
          expect(resumed.episode?.id == first, isTrue);
          resumeWindow.failure = NativeEvidenceFailure.generationChanged;
          expect(snapshot.generation, generation);
          expect(snapshot.backend, backend);
          resumeWindow.failure = NativeEvidenceFailure.nativeError;
          expect(snapshot.phase, PlaybackEvidencePhase.playing);
          final currentMs = snapshot.positionMs!;
          if (currentMs > highMs) {
            highMs = currentMs;
            advances++;
          }
          if (advances >= 2 && currentMs ~/ 1000 > saved) break;
        }
        resumeWindow.failure = NativeEvidenceFailure.clockThreshold;
        expect(advances, greaterThanOrEqualTo(2));
        expect(snapshot.positionMs! ~/ 1000, greaterThan(saved));
        resumeWindow.markPassed();
      } finally {
        resumeWindow.finish();
      }
      await tap('暂停');
      final finalSeconds = await checkPaused(resumed);
      expect(finalSeconds, inInclusiveRange(saved + 1, saved + 3));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await waitFor(find.text('返回片库'));
      await waitFor(find.text('续播 ${clock(finalSeconds)}'));
      await unmountAndCheckProgress(finalSeconds);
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
  if (Platform.isWindows) {
    testWidgets(
      'switch and resume through the Windows HTTP player',
      checkRelayPlayback,
    );
  }
}
