import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:xingyu/build_identity.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/playback.dart';

import '../integration_test/preview_probe.dart';
import '../integration_test/support/playback_evidence.dart';

class _Backend extends ValueNotifier<VideoPlayerValue>
    implements PlaybackBackend {
  _Backend() : super(const VideoPlayerValue(duration: Duration(seconds: 30)));

  @override
  Future<void> initialize() async =>
      value = value.copyWith(isInitialized: true);
  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async =>
      value = value.copyWith(position: position);
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> dispose() async => super.dispose();
  @override
  Widget get surface => const SizedBox.shrink();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> lines;
  late NativePlaybackRecorder recorder;
  late Library library;
  late Catalog catalog;
  late Playback player;
  late _Backend backend;

  List<Map<String, dynamic>> records() => [
    for (final line in lines)
      jsonDecode(line.substring(NativePlaybackRecorder.prefix.length))
          as Map<String, dynamic>,
  ];

  setUp(() async {
    lines = [];
    recorder = NativePlaybackRecorder(
      identity: const BuildIdentity.unknown(),
      suite: NativeEvidenceSuite.localPlayback,
      role: NativeEvidenceRole.localUnit,
      candidateMatched: false,
      output: lines.add,
    );
    library = await Library.temporary();
    catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
    backend = _Backend();
    player = Playback(library, catalog, factory: (_) => backend);
  });

  tearDown(() async {
    await player.close();
    player.dispose();
    library.dispose();
  });

  test(
    'default output reaches the integration test print channel intact',
    () async {
      await player.select(catalog.items.first.episodes.first);
      final transported = <String>[];
      runZoned(
        () {
          final defaultRecorder = NativePlaybackRecorder(
            identity: const BuildIdentity.unknown(),
            suite: NativeEvidenceSuite.localPlayback,
            role: NativeEvidenceRole.localUnit,
            candidateMatched: false,
          );
          final attempt = defaultRecorder.beginAttempt(
            NativeEvidenceScenario.local,
          );
          final window = defaultRecorder.window(
            attempt,
            NativeEvidenceWindowKind.advance,
          );
          window.sample(player);
          backend.value = backend.value.copyWith(
            position: const Duration(milliseconds: 785),
          );
          window.sample(player);
          window.markPassed();
          window.finish();
          attempt.finish(NativeEvidenceOutcome.passed, player: player);
          defaultRecorder.complete(
            outcome: NativeEvidenceOutcome.passed,
            player: player,
          );
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => transported.add(line),
        ),
      );
      expect(
        transported,
        isNotEmpty,
        reason: 'Integration tests forward the package:test print channel.',
      );
      final output = <Map<String, dynamic>>[];
      for (final line in transported) {
        expect(line, startsWith(NativePlaybackRecorder.prefix));
        output.add(
          jsonDecode(line.substring(NativePlaybackRecorder.prefix.length))
              as Map<String, dynamic>,
        );
      }
      expect(output.map((record) => record['record']), [
        'header',
        'action',
        'windowStart',
        'sample',
        'sample',
        'windowEnd',
        'action',
        'sessionEnd',
      ]);
      expect(
        output
            .where((record) => record['record'] == 'sample')
            .map((record) => record['positionMs']),
        [0, 785],
      );
      expect(output.last['complete'], isTrue);
      expect(output.last['outcome'], 'passed');
    },
  );

  test(
    'default output keeps long failure records synchronous and unwrapped',
    () async {
      await player.select(catalog.items.first.episodes.first);
      for (var index = 1; index <= 8; index++) {
        backend.value = backend.value.copyWith(
          position: Duration(milliseconds: index),
        );
      }
      final transported = <String>[];
      runZoned(
        () {
          final defaultRecorder = NativePlaybackRecorder(
            identity: const BuildIdentity.unknown(),
            suite: NativeEvidenceSuite.localPlayback,
            role: NativeEvidenceRole.localUnit,
            candidateMatched: false,
          );
          final attempt = defaultRecorder.beginAttempt(
            NativeEvidenceScenario.local,
          );
          defaultRecorder.observe(attempt, player);
          attempt.finish(NativeEvidenceOutcome.failed, player: player);
          defaultRecorder.complete(
            outcome: NativeEvidenceOutcome.failed,
            player: player,
          );
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => transported.add(line),
        ),
      );
      expect(transported, hasLength(6));
      expect(transported.any((line) => line.length > 1024), isTrue);
      final output = <Map<String, dynamic>>[];
      for (final line in transported) {
        expect(line, startsWith(NativePlaybackRecorder.prefix));
        output.add(
          jsonDecode(line.substring(NativePlaybackRecorder.prefix.length))
              as Map<String, dynamic>,
        );
      }
      final failure = output.singleWhere(
        (record) =>
            record['record'] == 'action' && record['event'] == 'failure',
      );
      expect(failure['evidence']['samples'], isNotEmpty);
      expect(output.last['record'], 'sessionEnd');
      expect(output.last['complete'], isTrue);
      expect(output.last['outcome'], 'failed');
    },
  );

  test('window buffers initial and every raw poll until finally with real elapsed time', () async {
    await player.select(catalog.items.first.episodes.first);
    final attempt = recorder.beginAttempt(NativeEvidenceScenario.local);
    final window = recorder.window(attempt, NativeEvidenceWindowKind.advance);
    final outputBefore = lines.length;
    final initial = window.sample(player);
    backend.value = backend.value.copyWith(isBuffering: true);
    window.sample(player);
    window.sample(player);
    expect(lines.length, outputBefore);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    backend.value = backend.value.copyWith(
      position: const Duration(milliseconds: 785),
    );
    window.sample(player);
    window.markPassed();
    window.finish();
    final samples = records()
        .where((record) => record['record'] == 'sample')
        .toList();
    expect(samples.map((record) => record['positionMs']), [0, 0, 0, 785]);
    expect(samples.map((record) => record['seq']), [1, 2, 3, 4]);
    expect(
      samples.last['elapsedUs'] as int,
      greaterThan(samples.first['elapsedUs'] as int),
    );
    expect(samples.last['elapsedUs'] as int, greaterThanOrEqualTo(2000));
    expect(samples.first['backend'], initial.backend);
    expect(samples[1]['buffering'], isTrue);
    attempt.finish(NativeEvidenceOutcome.passed, player: player);
    recorder.complete(outcome: NativeEvidenceOutcome.passed, player: player);
    expect(records().last['complete'], isTrue);
    expect(records().last['samples'], 4);
  });

  test(
    'assertion failure keeps its window and product report after a later pass',
    () async {
      await player.select(catalog.items.first.episodes.first);
      final failedAttempt = recorder.beginAttempt(
        NativeEvidenceScenario.blender,
      );
      final window = recorder.window(
        failedAttempt,
        NativeEvidenceWindowKind.resumeAdvance,
      );
      try {
        window.sample(player);
        backend.value = backend.value.copyWith(
          position: const Duration(milliseconds: 785),
        );
        window.sample(player);
        window.failure = NativeEvidenceFailure.clockThreshold;
        throw StateError('private native failure text');
      } catch (_) {
        // The real test rethrows its assertion. This fixture also exercises a
        // separately numbered later attempt without changing the failed record.
      } finally {
        window.finish();
      }
      failedAttempt.finish(NativeEvidenceOutcome.failed, player: player);
      final later = recorder.beginAttempt(
        NativeEvidenceScenario.blender,
        parent: failedAttempt,
      );
      final nextWindow = recorder.window(
        later,
        NativeEvidenceWindowKind.advance,
      );
      nextWindow.sample(player);
      nextWindow.markPassed();
      nextWindow.finish();
      later.finish(NativeEvidenceOutcome.passed, player: player);
      recorder.complete(outcome: NativeEvidenceOutcome.passed, player: player);
      final ends = records()
          .where((record) => record['record'] == 'windowEnd')
          .toList();
      expect(ends.first['outcome'], 'failed');
      expect(ends.first['failure'], 'clockThreshold');
      expect(ends.last['outcome'], 'passed');
      expect(records().last['outcome'], 'failed');
      expect(lines.join(), isNot(contains('private native failure text')));
    },
  );

  test('capacity truncation fails a successful window and marks session incomplete', () async {
    await player.select(catalog.items.first.episodes.first);
    final attempt = recorder.beginAttempt(NativeEvidenceScenario.relay);
    final window = recorder.window(attempt, NativeEvidenceWindowKind.advance);
    for (var i = 0; i < 130; i++) {
      window.sample(player);
    }
    window.markPassed();
    expect(window.finish, throwsStateError);
    recorder.complete(outcome: NativeEvidenceOutcome.failed, player: player);
    final end = records().firstWhere(
      (record) => record['record'] == 'windowEnd',
    );
    expect(end['samples'], 128);
    expect(end['truncated'], 2);
    expect(end['complete'], isFalse);
    expect(end['outcome'], 'incomplete');
    expect(records().last['complete'], isFalse);
  });

  test(
    'failure before the first advance retains a start observation and report',
    () async {
      final attempt = recorder.beginAttempt(
        NativeEvidenceScenario.hongguo,
        candidate: 1,
      );
      recorder.observe(attempt, player);
      backend.value = VideoPlayerValue.erroneous(
        'https://secret.example/title',
      );
      attempt.finish(NativeEvidenceOutcome.failed, player: player);
      recorder.complete(outcome: NativeEvidenceOutcome.failed, player: player);
      final failure = records().firstWhere(
        (record) =>
            record['record'] == 'action' && record['event'] == 'failure',
      );
      expect(failure['snapshot'], isNotNull);
      expect(failure['evidence'], isNotNull);
      expect(records().last['outcome'], 'failed');
      expect(lines.join(), isNot(contains('secret.example')));
    },
  );

  test('a header without observations cannot become complete', () {
    recorder.complete(outcome: NativeEvidenceOutcome.passed);
    expect(records().last['complete'], isFalse);
    expect(records().last['outcome'], 'incomplete');
  });

  test(
    'one recorder associates new player and backend IDs across remounts',
    () async {
      await player.select(catalog.items.first.episodes.first);
      final before = recorder.beginAttempt(NativeEvidenceScenario.local);
      final initial = recorder.observe(before, player);
      before.finish(NativeEvidenceOutcome.passed, player: player);
      await player.close();
      player.dispose();
      player = Playback(library, catalog, factory: (_) => _Backend());
      await player.select(catalog.items.first.episodes.first);
      final after = recorder.beginAttempt(
        NativeEvidenceScenario.local,
        parent: before,
        action: NativeEvidenceAction.remount,
        checkpointSeconds: 6,
      );
      final remounted = recorder.observe(after, player);
      expect(initial.generation, remounted.generation);
      expect(initial.player, isNot(remounted.player));
      expect(initial.backend, isNot(remounted.backend));
      final actions = records()
          .where((record) => record['event'] == 'attemptStart')
          .toList();
      expect(actions.last['parentAttempt'], before.id);
      expect(actions.last['checkpointSeconds'], 6);
      after.finish(NativeEvidenceOutcome.passed, player: player);
      recorder.complete(outcome: NativeEvidenceOutcome.failed, player: player);
    },
  );

  test(
    'preview failure helpers never expose lookup, native error or episode text',
    () {
      for (final callback in <void Function()>[
        () => previewUnavailable(StateError('private-domain.example')),
        () => previewUnavailable(null, playbackError: 'private credentials'),
        () => const PreviewCheckpoint('private-series-title', 6).verify({}),
      ]) {
        try {
          callback();
          fail('Expected closed preview failure');
        } on StateError catch (error) {
          expect(error.toString(), isNot(contains('private')));
        }
      }
    },
  );
}
