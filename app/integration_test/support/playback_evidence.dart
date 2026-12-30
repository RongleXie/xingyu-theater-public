import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:xingyu/build_identity.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/playback.dart';

enum NativeEvidenceSuite { localPlayback, relayPlayback, streamPlayback }

enum NativeEvidenceRole { debugIntegration, releaseCandidate, localUnit }

enum NativeEvidenceScenario { local, blender, hongguo, relay }

enum NativeEvidenceAction {
  start,
  switchEpisode,
  resume,
  remount,
  retryLookup,
  detail,
  detailRetry,
  pause,
  seek,
  checkpoint,
  unmount,
  returnToResults,
}

enum NativeEvidenceWindowKind { advance, resumeAdvance, firstReading, pause }

enum NativeEvidenceOutcome { passed, failed, unavailable, incomplete }

enum NativeEvidenceFailure {
  none,
  assertion,
  nativeError,
  clockThreshold,
  firstReading,
  checkpoint,
  generationChanged,
  episodeChanged,
  identityMismatch,
  capacity,
  navigation,
}

enum _ActionEvent { attemptStart, observation, attemptEnd, failure }

/// The test owns this recorder across Theater remounts. The real Stopwatch is
/// independent of Flutter's pump durations and of each Playback instance.
/// Only typed fields and the shared, validated build identity are serialized.
final class NativePlaybackRecorder {
  NativePlaybackRecorder({
    required BuildIdentity identity,
    required this.suite,
    required NativeEvidenceRole role,
    required bool candidateMatched,
    void Function(String)? output,
  }) : _output = output ?? _printRecord {
    _emit('header', {
      'role': role.name,
      'identity': identity.toJson(),
      'candidateMatched': candidateMatched,
      'clock': PlaybackEvidenceClock.monotonic.name,
    });
  }

  static const prefix = 'PLAYBACK_EVIDENCE ';
  static int _nextSession = 0;
  final int _session = ++_nextSession;
  final NativeEvidenceSuite suite;
  final void Function(String) _output;
  final _clock = Stopwatch()..start();
  final _openAttempts = <NativePlaybackAttempt>{};
  final _openWindows = <NativePlaybackWindow>{};
  int _attempts = 0;
  int _windows = 0;
  int _samples = 0;
  int _observations = 0;
  bool _overflow = false;
  bool _hasFailed = false;
  bool _finished = false;

  static void _printRecord(String line) {
    // Integration tests forward package:test print events. Keep each JSON
    // record synchronous and unwrapped so the host can validate the full line.
    debugPrintSynchronously(line, wrapWidth: null);
  }

  static Future<NativePlaybackRecorder> load(NativeEvidenceSuite suite) async {
    final identity = await BuildIdentity.load();
    final environment = Platform.environment;
    final candidateMatched = identity.matchesCandidate(
      commit: environment['GITHUB_SHA'] ?? '',
      run: environment['GITHUB_RUN_ID'] ?? '',
      runAttempt: environment['GITHUB_RUN_ATTEMPT'] ?? '',
    );
    final recorder = NativePlaybackRecorder(
      identity: identity,
      suite: suite,
      role: kReleaseMode
          ? NativeEvidenceRole.releaseCandidate
          : NativeEvidenceRole.debugIntegration,
      candidateMatched: candidateMatched,
    );
    if ((environment['CI'] == 'true' || identity.isCi) && !candidateMatched) {
      recorder.complete(outcome: NativeEvidenceOutcome.incomplete);
      throw StateError(NativeEvidenceFailure.identityMismatch.name);
    }
    return recorder;
  }

  void _emit(String record, Map<String, Object?> fields) {
    _output(
      '$prefix${jsonEncode({'schemaVersion': 1, 'record': record, 'suite': suite.name, 'session': _session, 'elapsedUs': _clock.elapsedMicroseconds, ...fields})}',
    );
  }

  NativePlaybackAttempt beginAttempt(
    NativeEvidenceScenario scenario, {
    NativeEvidenceAction action = NativeEvidenceAction.start,
    NativePlaybackAttempt? parent,
    int? candidate,
    int? checkpointSeconds,
  }) {
    final attempt = NativePlaybackAttempt._(
      this,
      ++_attempts,
      parent?.id,
      candidate ?? parent?.candidate,
      scenario,
      action,
      checkpointSeconds,
    );
    _openAttempts.add(attempt);
    _emit('action', {
      ...attempt._fields,
      'event': _ActionEvent.attemptStart.name,
      'outcome': null,
      'snapshot': null,
      'evidence': null,
    });
    return attempt;
  }

  NativePlaybackWindow window(
    NativePlaybackAttempt attempt,
    NativeEvidenceWindowKind kind,
  ) {
    final window = NativePlaybackWindow._(this, attempt, ++_windows);
    _openWindows.add(window);
    _emit('windowStart', {
      ...attempt._fields,
      'window': window.id,
      'kind': kind.name,
    });
    return window;
  }

  PlaybackEvidenceSnapshot observe(
    NativePlaybackAttempt attempt,
    Playback player, {
    NativeEvidenceAction? action,
    int? checkpointSeconds,
  }) {
    final snapshot = player.evidenceSnapshot;
    _observations++;
    _emit('action', {
      ...attempt._fields,
      if (action != null) 'action': action.name,
      'checkpointSeconds': ?checkpointSeconds,
      'event': _ActionEvent.observation.name,
      'outcome': null,
      'snapshot': snapshot.toJson(),
      'evidence': null,
    });
    return snapshot;
  }

  void complete({required NativeEvidenceOutcome outcome, Playback? player}) {
    if (_finished) return;
    if (_openWindows.isNotEmpty) _overflow = true;
    for (final window in _openWindows.toList()) {
      window.finish();
    }
    for (final attempt in _openAttempts.toList()) {
      attempt.finish(NativeEvidenceOutcome.failed, player: player);
    }
    if (_hasFailed && outcome == NativeEvidenceOutcome.passed) {
      outcome = NativeEvidenceOutcome.failed;
    }
    if (outcome != NativeEvidenceOutcome.passed) {
      final snapshot = player?.evidenceSnapshot;
      if (snapshot != null) _observations++;
      _emit('action', {
        'event': _ActionEvent.failure.name,
        'testAttempt': null,
        'parentAttempt': null,
        'candidate': null,
        'scenario': null,
        'action': null,
        'checkpointSeconds': null,
        'outcome': outcome.name,
        'snapshot': snapshot?.toJson(),
        'evidence': player?.playbackEvidence.toJson(),
      });
    }
    final complete =
        !_overflow &&
        _openWindows.isEmpty &&
        (_samples > 0 || _observations > 0) &&
        (outcome != NativeEvidenceOutcome.passed || _windows > 0);
    _emit('sessionEnd', {
      'outcome': complete
          ? outcome.name
          : NativeEvidenceOutcome.incomplete.name,
      'complete': complete,
      'windows': _windows,
      'samples': _samples,
      'attempts': _attempts,
    });
    _finished = true;
    _clock.stop();
  }
}

final class NativePlaybackAttempt {
  NativePlaybackAttempt._(
    this._recorder,
    this.id,
    this.parentId,
    this.candidate,
    this.scenario,
    this.action,
    this.checkpointSeconds,
  );

  final NativePlaybackRecorder _recorder;
  final int id;
  final int? parentId;
  final int? candidate;
  final NativeEvidenceScenario scenario;
  final NativeEvidenceAction action;
  final int? checkpointSeconds;
  bool _finished = false;

  Map<String, Object?> get _fields => {
    'testAttempt': id,
    'parentAttempt': parentId,
    'candidate': candidate,
    'scenario': scenario.name,
    'action': action.name,
    'checkpointSeconds': checkpointSeconds,
  };

  void finish(NativeEvidenceOutcome outcome, {Playback? player}) {
    if (_finished) return;
    _finished = true;
    if (outcome == NativeEvidenceOutcome.failed) _recorder._hasFailed = true;
    _recorder._openAttempts.remove(this);
    final snapshot = player?.evidenceSnapshot;
    if (snapshot != null) _recorder._observations++;
    _recorder._emit('action', {
      ..._fields,
      'event': _ActionEvent.attemptEnd.name,
      'outcome': outcome.name,
      'snapshot': snapshot?.toJson(),
      'evidence': outcome == NativeEvidenceOutcome.failed
          ? player?.playbackEvidence.toJson()
          : null,
    });
  }
}

final class _NativeSample {
  const _NativeSample(this.seq, this.elapsedUs, this.snapshot);

  final int seq;
  final int elapsedUs;
  final PlaybackEvidenceSnapshot snapshot;

  Map<String, Object?> toJson() => {
    ...snapshot.toJson(),
    'playbackElapsedUs': snapshot.elapsedUs,
    'elapsedUs': elapsedUs,
    'seq': seq,
  };
}

final class NativePlaybackWindow {
  NativePlaybackWindow._(this._recorder, this.attempt, this.id);

  static const capacity = 128;
  final NativePlaybackRecorder _recorder;
  final NativePlaybackAttempt attempt;
  final int id;
  final _samples = <_NativeSample>[];
  int _truncated = 0;
  bool _finished = false;
  NativeEvidenceFailure failure = NativeEvidenceFailure.assertion;
  NativeEvidenceOutcome _outcome = NativeEvidenceOutcome.failed;

  PlaybackEvidenceSnapshot sample(Playback player) {
    final snapshot = player.evidenceSnapshot;
    final sample = _NativeSample(
      ++_recorder._samples,
      _recorder._clock.elapsedMicroseconds,
      snapshot,
    );
    if (_samples.length < capacity) {
      _samples.add(sample);
    } else {
      _truncated++;
      _recorder._overflow = true;
    }
    return snapshot;
  }

  void markPassed() {
    _outcome = NativeEvidenceOutcome.passed;
    failure = NativeEvidenceFailure.none;
  }

  void markUnavailable() {
    _outcome = NativeEvidenceOutcome.unavailable;
    failure = NativeEvidenceFailure.none;
  }

  void finish() {
    if (_finished) return;
    _finished = true;
    if (_outcome == NativeEvidenceOutcome.failed) _recorder._hasFailed = true;
    _recorder._openWindows.remove(this);
    final complete = _truncated == 0 && _samples.isNotEmpty;
    if (!complete) _recorder._overflow = true;
    for (final sample in _samples) {
      _recorder._emit('sample', {
        'window': id,
        'testAttempt': attempt.id,
        ...sample.toJson(),
      });
    }
    _recorder._emit('windowEnd', {
      'window': id,
      'testAttempt': attempt.id,
      'outcome': complete
          ? _outcome.name
          : NativeEvidenceOutcome.incomplete.name,
      'failure': _truncated == 0
          ? failure.name
          : NativeEvidenceFailure.capacity.name,
      'samples': _samples.length,
      'truncated': _truncated,
      'complete': complete,
    });
    _samples.clear();
    if (!complete && _outcome == NativeEvidenceOutcome.passed) {
      throw StateError(NativeEvidenceFailure.capacity.name);
    }
  }
}
