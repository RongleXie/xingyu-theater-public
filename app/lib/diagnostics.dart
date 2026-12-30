import 'dart:convert';

// Playback diagnostics use only closed vocabularies. Even a redacted URL
// would expose a host, and decoder messages can contain paths and headers.
enum PlaybackOrigin {
  asset('内置样片'),
  download('下载文件'),
  hongguo('红果首集'),
  blender('Blender'),
  online('在线片源');

  const PlaybackOrigin(this.label);
  final String label;
}

enum PlaybackStage {
  release('释放播放器'),
  resolve('解析地址'),
  relay('代理启动'),
  read('代理读流'),
  file('打开文件'),
  open('打开片源'),
  initialize('初始化'),
  restore('恢复位置'),
  progress('读取进度'),
  play('开始播放'),
  pause('暂停'),
  seek('跳转位置'),
  stall('播放停滞'),
  callback('播放器回调');

  const PlaybackStage(this.label);
  final String label;
}

enum PlaybackFailureKind {
  timeout('超时'),
  connection('连接异常'),
  response('响应异常'),
  noPreview('无公开试看'),
  invalid('数据无效'),
  missing('缺失或损坏'),
  file('文件访问异常'),
  unknown('原因未知');

  const PlaybackFailureKind(this.label);
  final String label;
}

String playbackFailureSummary({
  required PlaybackOrigin origin,
  required PlaybackStage stage,
  required PlaybackFailureKind kind,
  required Duration elapsed,
  required bool resumed,
  required bool clockAdvanced,
}) =>
    '${origin.label} · ${stage.label} · ${kind.label} · '
    '${elapsed.inMilliseconds} 毫秒 · ${resumed ? '续播' : '从头'} · '
    '${clockAdvanced ? '时钟已前进' : '时钟未前进'}';

enum PlaybackEvidenceClock { monotonic, injected }

enum PlaybackEvidenceTrigger { callback, poll, watchdog, command, failure }

enum PlaybackEvidencePhase { idle, loading, playing, paused, failed }

enum PlaybackAttemptAction { start, resume, restart, retry }

enum PlaybackAttemptOutcome {
  loading,
  ready,
  observedProgress,
  failed,
  cancelled,
  closed,
}

enum PlaybackReadEvidence { timeout, interrupted }

/// A synchronous observation of one backend value. The timestamp belongs to
/// the Dart observer, and is not a decoder-internal sampling timestamp.
/// Missing backends have null native fields, including the raw position.
final class PlaybackEvidenceSnapshot {
  const PlaybackEvidenceSnapshot({
    required this.elapsedUs,
    required this.clock,
    required this.player,
    required this.backend,
    required this.attempt,
    required this.generation,
    required this.positionMs,
    required this.buffering,
    required this.playing,
    required this.initialized,
    required this.hasError,
    required this.loading,
    required this.foreground,
    required this.seekPending,
    required this.phase,
  });

  final int elapsedUs;
  final PlaybackEvidenceClock clock;
  final int player;
  final int? backend;
  final int attempt;
  final int generation;
  final int? positionMs;
  final bool? buffering;
  final bool? playing;
  final bool? initialized;
  final bool? hasError;
  final bool loading;
  final bool foreground;
  final bool seekPending;
  final PlaybackEvidencePhase phase;

  Map<String, Object?> toJson() => {
    'elapsedUs': elapsedUs,
    'clock': clock.name,
    'player': player,
    'backend': backend,
    'attempt': attempt,
    'generation': generation,
    'positionMs': positionMs,
    'buffering': buffering,
    'playing': playing,
    'initialized': initialized,
    'hasError': hasError,
    'loading': loading,
    'foreground': foreground,
    'seekPending': seekPending,
    'phase': phase.name,
  };
}

final class PlaybackEvidenceSample {
  const PlaybackEvidenceSample(this.seq, this.trigger, this.snapshot);

  final int seq;
  final PlaybackEvidenceTrigger trigger;
  final PlaybackEvidenceSnapshot snapshot;

  Map<String, Object?> toJson() => {
    'seq': seq,
    'trigger': trigger.name,
    ...snapshot.toJson(),
  };
}

final class PlaybackAttemptSummary {
  const PlaybackAttemptSummary({
    required this.attempt,
    required this.parentAttempt,
    required this.player,
    required this.backend,
    required this.generation,
    required this.origin,
    required this.action,
    required this.startedElapsedUs,
    required this.endedElapsedUs,
    required this.resumed,
    required this.clockAdvanced,
    required this.outcome,
    this.stage,
    this.triggerStage,
    this.failureKind,
    this.readFailure,
  });

  final int attempt;
  final int? parentAttempt;
  final int player;
  final int? backend;
  final int generation;
  final PlaybackOrigin origin;
  final PlaybackAttemptAction action;
  final int startedElapsedUs;
  final int? endedElapsedUs;
  final bool resumed;
  final bool clockAdvanced;
  final PlaybackAttemptOutcome outcome;
  final PlaybackStage? stage;
  final PlaybackStage? triggerStage;
  final PlaybackFailureKind? failureKind;
  final PlaybackReadEvidence? readFailure;

  Map<String, Object?> toJson() => {
    'attempt': attempt,
    'parentAttempt': parentAttempt,
    'player': player,
    'backend': backend,
    'generation': generation,
    'origin': origin.name,
    'action': action.name,
    'startedElapsedUs': startedElapsedUs,
    'endedElapsedUs': endedElapsedUs,
    'resumed': resumed,
    'clockAdvanced': clockAdvanced,
    'outcome': outcome.name,
    'stage': stage?.name,
    'triggerStage': triggerStage?.name,
    'failureKind': failureKind?.name,
    'readFailure': readFailure?.name,
  };

  String get summary =>
      '尝试 $attempt · 播放器 $player · '
      '${backend == null ? '无后端' : '后端 $backend'} · '
      '代次 $generation · ${origin.label} · ${outcome.name}'
      '${stage == null ? '' : ' · ${stage!.label}'}'
      '${failureKind == null ? '' : ' · ${failureKind!.label}'}'
      ' · ${endedElapsedUs == null ? '尚未结束' : '${(endedElapsedUs! - startedElapsedUs) ~/ 1000} 毫秒'}'
      ' · ${resumed ? '续播' : '从头'} · '
      '${clockAdvanced ? '观察到时钟增长' : '未观察到时钟增长'}';
}

final class PlaybackFailureEvidence {
  PlaybackFailureEvidence(
    this.attempt,
    Iterable<PlaybackEvidenceSample> samples,
    this.samplesTruncated,
  ) : samples = List.unmodifiable(samples);

  final PlaybackAttemptSummary attempt;
  final List<PlaybackEvidenceSample> samples;
  final int samplesTruncated;

  Map<String, Object?> toJson() => {
    'attempt': attempt.toJson(),
    'samples': [for (final sample in samples) sample.toJson()],
    'samplesTruncated': samplesTruncated,
  };
}

final class PlaybackEvidenceReport {
  PlaybackEvidenceReport({
    required Iterable<PlaybackEvidenceSample> samples,
    required Iterable<PlaybackAttemptSummary> attempts,
    required this.samplesTruncated,
    required this.attemptsTruncated,
    required this.firstFailure,
  }) : samples = List.unmodifiable(samples),
       attempts = List.unmodifiable(attempts);

  final List<PlaybackEvidenceSample> samples;
  final List<PlaybackAttemptSummary> attempts;
  final int samplesTruncated;
  final int attemptsTruncated;
  final PlaybackFailureEvidence? firstFailure;

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'samples': [for (final sample in samples) sample.toJson()],
    'attempts': [for (final attempt in attempts) attempt.toJson()],
    'samplesTruncated': samplesTruncated,
    'attemptsTruncated': attemptsTruncated,
    'firstFailure': firstFailure?.toJson(),
  };

  String get summary => [
    firstFailure == null
        ? '本会话尚无播放失败记录'
        : '本会话首次失败 · ${firstFailure!.attempt.summary}',
    if (firstFailure != null)
      '首次失败保留 ${firstFailure!.samples.length} 条样本，'
          '此前已截断 ${firstFailure!.samplesTruncated} 条',
    '最近样本 ${samples.length} 条，已截断 $samplesTruncated 条',
    '最近尝试 ${attempts.length} 次，已截断 $attemptsTruncated 次',
    for (final attempt in attempts.reversed) attempt.summary,
    '时钟增长仅表示产品观察结果，原生验收另行判定',
  ].join('\n');
}

/// Bounded memory owned by one profile's Playback. No arbitrary strings enter
/// this encoder, and retaining the first failure never retains native objects.
final class PlaybackEvidenceHistory {
  static const sampleCapacity = 64;
  static const attemptCapacity = 16;
  final _samples = <PlaybackEvidenceSample>[];
  final _attempts = <PlaybackAttemptSummary>[];
  int _sequence = 0;
  int _samplesTruncated = 0;
  int _attemptsTruncated = 0;
  PlaybackFailureEvidence? _firstFailure;

  void record(
    PlaybackEvidenceSnapshot snapshot,
    PlaybackEvidenceTrigger trigger,
  ) {
    _samples.add(PlaybackEvidenceSample(++_sequence, trigger, snapshot));
    if (_samples.length > sampleCapacity) {
      _samples.removeAt(0);
      _samplesTruncated++;
    }
  }

  void updateAttempt(PlaybackAttemptSummary attempt) {
    final index = _attempts.indexWhere(
      (item) => item.attempt == attempt.attempt,
    );
    if (index >= 0) {
      _attempts[index] = attempt;
    } else {
      _attempts.add(attempt);
      if (_attempts.length > attemptCapacity) {
        _attempts.removeAt(0);
        _attemptsTruncated++;
      }
    }
    if (attempt.outcome == PlaybackAttemptOutcome.failed) {
      _firstFailure ??= PlaybackFailureEvidence(
        attempt,
        _samples,
        _samplesTruncated,
      );
    }
  }

  PlaybackEvidenceReport get report => PlaybackEvidenceReport(
    samples: _samples,
    attempts: _attempts,
    samplesTruncated: _samplesTruncated,
    attemptsTruncated: _attemptsTruncated,
    firstFailure: _firstFailure,
  );

  void clear() {
    _samples.clear();
    _attempts.clear();
    _samplesTruncated = _attemptsTruncated = _sequence = 0;
    _firstFailure = null;
  }
}

final _secretKey = RegExp(
  r'(token|cookie|password|passwd|secret|credential|authorization|api[_-]?key|sign|signature|账号|密码|令牌|密钥)',
  caseSensitive: false,
);
final _url = RegExp(r'https?://[^\s]+');
final _field = RegExp(
  r'''("?[A-Za-z0-9_-]*(?:token|cookie|password|passwd|secret|credential|authorization|api[_-]?key|sign|signature|账号|密码|令牌|密钥)[A-Za-z0-9_-]*"?\s*[=:：]\s*)("?[^\s,"}]+"?)''',
  caseSensitive: false,
);

String redactDiagnostics(String input) {
  var output = input.replaceAllMapped(_url, (match) {
    final value = match.group(0)!;
    final uri = Uri.tryParse(value);
    return uri == null ? '[地址]' : '${uri.scheme}://${uri.host}/[已隐藏]';
  });
  output = output.replaceAllMapped(
    _field,
    (match) => _secretKey.hasMatch(match.group(1)!)
        ? '${match.group(1)!}[已隐藏]'
        : match.group(0)!,
  );
  return output;
}

String diagnosticsJson(Map<String, Object?> value) =>
    jsonEncode(_redactMap(value));

Map<String, Object?> _redactMap(Map<String, Object?> value) => {
  for (final entry in value.entries)
    entry.key: _secretKey.hasMatch(entry.key)
        ? '[已隐藏]'
        : _redactValue(entry.value),
};

Object? _redactValue(Object? value) => switch (value) {
  final Map map => _redactMap(Map<String, Object?>.from(map)),
  final List list => [for (final item in list) _redactValue(item)],
  final String text => redactDiagnostics(text),
  _ => value,
};
