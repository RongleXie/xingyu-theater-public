import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'catalog.dart';
import 'diagnostics.dart';
import 'hongguo.dart';
import 'media.dart';
import 'media_proxy.dart';
import 'online.dart';
import 'playback_features.dart';
import 'system_media_session.dart';

/// The native player boundary is also the injection point for deterministic tests.
abstract interface class PlaybackBackend {
  VideoPlayerValue get value;
  Widget get surface;
  void addListener(VoidCallback callback);
  void removeListener(VoidCallback callback);
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> dispose();
}

@visibleForTesting
PlaybackBackend videoBackendForTesting(VideoPlayerController controller) =>
    _VideoBackend.withController(controller);

class _VideoBackend implements PlaybackBackend {
  _VideoBackend(Episode episode) : _controller = _open(episode.asset);
  _VideoBackend.file(File file)
    : _controller = VideoPlayerController.file(
        file,
        videoPlayerOptions: _options,
      );
  _VideoBackend.network(Uri url, {Map<String, String> headers = const {}})
    : _controller = VideoPlayerController.networkUrl(
        url,
        httpHeaders: headers,
        videoPlayerOptions: _options,
      );
  _VideoBackend.withController(this._controller);

  final VideoPlayerController _controller;
  // video_player marks itself disposed before awaiting native teardown. A
  // second call can succeed without actually retrying a failed native release.
  late final Future<void> _disposal = _controller.dispose();

  // Playback owns app lifecycle pauses for both local and online media.
  static final _options = VideoPlayerOptions(allowBackgroundPlayback: true);

  static VideoPlayerController _open(String asset) {
    if (Platform.isWindows) {
      // video_player_win is registered by Flutter's generated plugin registrant.
      final root = File(Platform.resolvedExecutable).parent.path;
      final file = File('$root/data/flutter_assets/$asset');
      assert(() {
        debugPrint('Native player input opened (${file.lengthSync()} bytes)');
        return true;
      }());
      return VideoPlayerController.file(file, videoPlayerOptions: _options);
    }
    return VideoPlayerController.asset(asset, videoPlayerOptions: _options);
  }

  @override
  VideoPlayerValue get value => _controller.value;
  @override
  Widget get surface => Center(
    child: AspectRatio(
      aspectRatio: value.aspectRatio,
      child: VideoPlayer(_controller, key: ObjectKey(_controller)),
    ),
  );
  @override
  void addListener(VoidCallback callback) => _controller.addListener(callback);
  @override
  void removeListener(VoidCallback callback) =>
      _controller.removeListener(callback);
  @override
  Future<void> initialize() => _controller.initialize();
  @override
  Future<void> play() => _controller.play();
  @override
  Future<void> pause() => _controller.pause();
  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);
  @override
  Future<void> setSpeed(double speed) => _controller.setPlaybackSpeed(speed);
  @override
  Future<void> dispose() => _disposal;
}

class _ProxiedBackend implements PlaybackBackend {
  _ProxiedBackend(this._backend, this._route);

  final PlaybackBackend _backend;
  final MediaProxyRoute _route;
  late final Future<void> _disposal = _dispose();

  Future<void> _dispose() async {
    // A decoder waiting on a response must not keep that same route alive.
    await Future.wait([_route.close(), Future<void>.sync(_backend.dispose)]);
  }

  @override
  VideoPlayerValue get value => _backend.value;
  @override
  Widget get surface => _backend.surface;
  @override
  void addListener(VoidCallback callback) => _backend.addListener(callback);
  @override
  void removeListener(VoidCallback callback) =>
      _backend.removeListener(callback);
  @override
  Future<void> initialize() => _backend.initialize();
  @override
  Future<void> play() => _backend.play();
  @override
  Future<void> pause() => _backend.pause();
  @override
  Future<void> seekTo(Duration position) => _backend.seekTo(position);
  @override
  Future<void> setSpeed(double speed) => _backend.setSpeed(speed);
  @override
  Future<void> dispose() => _disposal;
}

class _PendingProgress {
  const _PendingProgress(this.seconds, this.revision, this.preserveOrder);

  final int seconds;
  final int revision;
  final bool preserveOrder;
}

PlaybackFailureKind _failureKind(Object error) => switch (error) {
  TimeoutException() => PlaybackFailureKind.timeout,
  SocketException() || HandshakeException() => PlaybackFailureKind.connection,
  HttpException() ||
  HongguoHttpError() ||
  HongguoChallenge() => PlaybackFailureKind.response,
  HongguoNoPreview() || HongguoNoEpisodes() => PlaybackFailureKind.noPreview,
  FormatException() ||
  HongguoStructureError() ||
  MediaResolutionFailure() => PlaybackFailureKind.invalid,
  FileSystemException() => PlaybackFailureKind.file,
  _ => PlaybackFailureKind.unknown,
};

class _RelayOpenFailure implements Exception {
  const _RelayOpenFailure(this.kind);
  final PlaybackFailureKind kind;
}

// Clock callbacks can arrive out of order after a seek. Keep the latest
// plausible sample even when it has not reached the five-second save interval.
class _SeekBarrier {
  _SeekBarrier(this.position, this._at, this._rate)
    : _limit = position.toDouble();

  int position;
  Duration _at;
  Duration? _lastReading;
  double _rate;
  double _limit;

  void sample(Duration now, VideoPlayerValue value, double rate) {
    _limit +=
        (now - _at).inMicroseconds * _rate / Duration.microsecondsPerSecond;
    _at = now;
    _rate = rate;
    // Pause, buffering and speed notifications reuse the previous clock.
    // Never reconsider a rejected sample just because time has passed.
    if (_lastReading == value.position) return;
    _lastReading = value.position;
    final seconds = value.position.inSeconds;
    if (seconds >= position && seconds <= _limit + 1) position = seconds;
  }
}

/// The TV and its paired remote both operate this one playback session.
class Playback extends ChangeNotifier with WidgetsBindingObserver {
  Playback(
    this._library,
    this._catalog, {
    PlaybackBackend Function(Episode)? factory,
    PlaybackBackend Function(File)? fileFactory,
    Duration Function()? elapsed,
    OnlineSource? source,
    HongguoSource? hongguo,
    this._resolver,
    PlaybackBackend Function(Uri)? networkFactory,
    PlaybackBackend Function(Uri, Map<String, String>)?
    networkFactoryWithHeaders,
    bool? preloadNetworkDecoder,
    PlaybackMediaSession? systemMediaSession,
    this.mediaProxy,
  }) : _factory = factory ?? _VideoBackend.new,
       _fileFactory = fileFactory ?? _VideoBackend.file,
       _elapsed = elapsed ?? _now,
       _evidenceClock = elapsed == null
           ? PlaybackEvidenceClock.monotonic
           : PlaybackEvidenceClock.injected,
       _source = source ?? const BlenderSource(),
       _hongguo = hongguo ?? const HongguoSource(),
       _preloadNetworkDecoder = preloadNetworkDecoder ?? !Platform.isWindows,
       _systemMediaSession = systemMediaSession ?? createPlaybackMediaSession(),
       _networkFactory = networkFactory ?? _VideoBackend.network,
       _networkFactoryWithHeaders =
           networkFactoryWithHeaders ?? _networkWithHeaders {
    _foreground = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached => false,
      _ => true,
    };
    WidgetsBinding.instance.addObserver(this);
  }

  final Library _library;
  Catalog _catalog;
  final OnlineSource _source;
  final HongguoSource _hongguo;
  final MediaResolver? _resolver;
  final bool _preloadNetworkDecoder;
  final MediaProxyServer? mediaProxy;
  final PlaybackMediaSession _systemMediaSession;
  bool _systemMediaSessionActive = false;
  bool? _lastSystemMediaPlaying;
  Future<void>? _systemMediaSessionActivation;
  final PlaybackBackend Function(Episode) _factory;
  final PlaybackBackend Function(File) _fileFactory;
  static final _clock = Stopwatch()..start();
  static Duration _now() => _clock.elapsed;
  final Duration Function() _elapsed;
  final PlaybackEvidenceClock _evidenceClock;
  static int _nextPlayerSequence = 0;
  static int _nextBackendSequence = 0;
  static final _backendSequences = Expando<int>();
  final int _playerSequence = ++_nextPlayerSequence;
  int? _backendSequence;
  VoidCallback? _backendListener;
  final _evidence = PlaybackEvidenceHistory();
  int _attempt = 0;
  int? _parentAttempt;
  int? _attemptBackend;
  int _attemptGeneration = 0;
  PlaybackAttemptAction _attemptAction = PlaybackAttemptAction.start;
  PlaybackAttemptOutcome _attemptOutcome = PlaybackAttemptOutcome.closed;

  /// Reads the backend reference, its value and the monotonic clock once.
  /// This does not update history, checkpoints, watchdogs or native state.
  PlaybackEvidenceSnapshot get evidenceSnapshot {
    final backend = _backend;
    VideoPlayerValue? value;
    try {
      value = backend?.value;
    } catch (_) {
      // Diagnostics must never replace a native command error or prevent
      // teardown. An unreadable value remains absent, with its backend ID.
    }
    return _snapshot(backend, value);
  }

  PlaybackEvidenceReport get playbackEvidence => _evidence.report;
  String get playbackEvidenceSummary => playbackEvidence.summary;

  PlaybackEvidenceSnapshot _snapshot(
    PlaybackBackend? backend,
    VideoPlayerValue? value,
  ) => PlaybackEvidenceSnapshot(
    elapsedUs: _elapsed().inMicroseconds,
    clock: _evidenceClock,
    player: _playerSequence,
    backend: backend == null ? null : _backendSequence,
    attempt: _attempt,
    generation: _generation,
    positionMs: value?.position.inMilliseconds,
    buffering: value?.isBuffering,
    playing: value?.isPlaying,
    initialized: value?.isInitialized,
    hasError: value?.hasError,
    loading: _loading,
    foreground: _foreground,
    seekPending: _seekPending,
    phase: _error != null
        ? PlaybackEvidencePhase.failed
        : _loading
        ? PlaybackEvidencePhase.loading
        : _episode == null
        ? PlaybackEvidencePhase.idle
        : value?.isPlaying == true
        ? PlaybackEvidencePhase.playing
        : PlaybackEvidencePhase.paused,
  );

  void _recordEvidence(
    PlaybackEvidenceTrigger trigger, {
    PlaybackEvidenceSnapshot? snapshot,
  }) {
    if (_disposed || _attempt == 0) return;
    _evidence.record(snapshot ?? evidenceSnapshot, trigger);
  }

  void _updateEvidence(
    PlaybackAttemptOutcome outcome, {
    PlaybackStage? stage,
    PlaybackStage? triggerStage,
    PlaybackFailureKind? kind,
    PlaybackReadEvidence? readFailure,
  }) {
    if (_disposed || _attempt == 0) return;
    _attemptOutcome = outcome;
    final ended = switch (outcome) {
      PlaybackAttemptOutcome.failed ||
      PlaybackAttemptOutcome.cancelled ||
      PlaybackAttemptOutcome.closed => _elapsed().inMicroseconds,
      _ => null,
    };
    _evidence.updateAttempt(
      PlaybackAttemptSummary(
        attempt: _attempt,
        parentAttempt: _parentAttempt,
        player: _playerSequence,
        backend: _attemptBackend,
        generation: _attemptGeneration,
        origin: _origin,
        action: _attemptAction,
        startedElapsedUs: _attemptStart.inMicroseconds,
        endedElapsedUs: ended,
        resumed: _resumed,
        clockAdvanced: _clockAdvanced,
        outcome: outcome,
        stage: stage,
        triggerStage: triggerStage,
        failureKind: kind,
        readFailure: readFailure,
      ),
    );
  }

  void _endEvidence() {
    if (_attempt == 0 ||
        _attemptOutcome == PlaybackAttemptOutcome.failed ||
        _attemptOutcome == PlaybackAttemptOutcome.cancelled ||
        _attemptOutcome == PlaybackAttemptOutcome.closed) {
      return;
    }
    _recordEvidence(PlaybackEvidenceTrigger.command);
    _updateEvidence(
      _loading
          ? PlaybackAttemptOutcome.cancelled
          : PlaybackAttemptOutcome.closed,
    );
  }

  final PlaybackBackend Function(Uri) _networkFactory;
  final PlaybackBackend Function(Uri, Map<String, String>)
  _networkFactoryWithHeaders;

  static PlaybackBackend _networkWithHeaders(
    Uri url,
    Map<String, String> headers,
  ) => _VideoBackend.network(url, headers: headers);

  Future<PlaybackBackend> _networkBackend(
    Uri url,
    Map<String, String> headers,
  ) async {
    final proxy = mediaProxy;
    if (proxy == null || (url.scheme != 'http' && url.scheme != 'https')) {
      return headers.isEmpty
          ? _networkFactory(url)
          : _networkFactoryWithHeaders(url, headers);
    }
    final MediaProxyRoute route;
    try {
      route = await proxy.open(url, headers);
    } catch (error) {
      throw _RelayOpenFailure(_failureKind(error));
    }
    try {
      return _ProxiedBackend(_networkFactory(route.uri), route);
    } catch (_) {
      await route.close();
      rethrow;
    }
  }

  void updateCatalog(Catalog catalog) => _catalog = catalog;

  static const _deadline = Duration(seconds: 15);
  PlaybackBackend? _backend;
  Episode? _episode;
  File? _offlineFile;
  bool get isOfflineFile => _offlineFile != null;
  int _generation = 0;
  bool _disposed = false;
  bool _hidden = false;
  // System media commands may permit background playback without showing UI.
  bool _foreground = true;
  bool _loading = false;
  String? _preloadingEpisodeId;
  bool _autoplay = false;
  // Keep an explicit restart through failed startup attempts. Once the
  // progress session is claimed, subsequent retries resume its new position.
  bool _pendingStartOver = false;
  String? _error;
  // Only this controller's most recent failure survives a close or retry.
  String? _lastFailureSummary;
  String? get lastFailureSummary => _lastFailureSummary;
  Duration _attemptStart = Duration.zero;
  bool _resumed = false;
  bool _clockAdvanced = false;
  Duration _clockBaseline = Duration.zero;
  Timer? _clockTimer;
  Duration? _lastAdvanceAt;
  Duration _lastClockPosition = Duration.zero;
  bool _waitingForClock = false;
  bool _seekPending = false;
  int _seekRequest = 0;
  String? get waitingNotice => _waitingForClock ? '播放暂未前进，正在等待恢复' : null;
  Object? _lookupError;
  Object? get lookupError => _lookupError;
  String? _saveError;
  final _unsaved = <String, _PendingProgress>{};
  final _writing = <String, Future<void>>{};
  // Once detached, an episode remains in memory for this window. Keep disk
  // retries separate, as both stores may issue the same revision number.
  Library? _temporary;
  final _temporaryNotices = <String, String>{};
  // Views can subscribe before the first disk failure. Forward only published
  // checkpoints, never the decoder's raw position ticks.
  final _windowProgress = ValueNotifier<Map<String, int>>(const {});
  late final Listenable progressChanges = Listenable.merge([
    _library,
    _windowProgress,
  ]);
  int? _sessionRevision;
  PlaybackBackend? _releaseFailed;
  Future<bool>? _releasing;
  String _selectedLineId = 'default';
  int? _selectedQuality;
  String? _lineError;
  SkipRange _skipRange = const SkipRange();
  bool _introSkipped = false;
  bool _outroSkipped = false;
  PlaybackBackend? _preparedBackend;
  Episode? _preparedEpisode;
  ({Episode episode, MediaPlan plan})? _preloaded;
  int _lineRequest = 0;
  String? get selectedLineId => _selectedLineId;
  String? get lineError => _lineError;

  void setSkipRange(SkipRange range) {
    _skipRange = range;
    _introSkipped = false;
    _outroSkipped = false;
    notifyListeners();
  }

  String get phase => _error != null
      ? 'failed'
      : _loading
      ? 'loading'
      : episode == null
      ? 'idle'
      : playing
      ? 'playing'
      : 'paused';
  bool get preloading => _preloadingEpisodeId != null;
  String? get preloadingEpisodeId => _preloadingEpisodeId;
  int _lastCheckpoint = 0;
  _SeekBarrier? _seekBarrier;
  double _effectiveRate(VideoPlayerValue value) =>
      value.isPlaying && !value.isBuffering ? _speed : 0;

  void _sampleClock(VideoPlayerValue value) {
    _seekBarrier?.sample(_elapsed(), value, _effectiveRate(value));
    if (_clockAdvanced || _loading) return;
    final sample = _seekBarrier == null
        ? value.position
        : Duration(seconds: _seekBarrier!.position);
    if (sample <= _clockBaseline) return;
    _clockBaseline = sample;
    _clockAdvanced = _autoplay && value.isPlaying && !value.isBuffering;
    if (_clockAdvanced && _attemptOutcome == PlaybackAttemptOutcome.ready) {
      _updateEvidence(PlaybackAttemptOutcome.observedProgress);
    }
  }

  void _stopClockWatch({bool notify = false}) {
    _clockTimer?.cancel();
    _clockTimer = null;
    _lastAdvanceAt = null;
    final wasWaiting = _waitingForClock;
    _waitingForClock = false;
    if (notify && wasWaiting && !_disposed) notifyListeners();
  }

  // A decoder may stop delivering events without reporting an error. The
  // timer observes the same backend and generation as normal clock samples.
  void _watchClock(VideoPlayerValue value, {bool reset = false}) {
    final backend = _backend;
    if (_disposed ||
        backend == null ||
        _error != null ||
        _loading ||
        !_foreground ||
        !_autoplay ||
        _starting ||
        _seekPending ||
        !value.isInitialized ||
        value.isCompleted) {
      _stopClockWatch();
      return;
    }
    if (value.hasError) {
      _fail(
        _generation,
        PlaybackStage.callback,
        evidence: _snapshot(backend, value),
      );
      return;
    }
    final now = _elapsed();
    final position = _seekBarrier == null
        ? value.position
        : Duration(seconds: _seekBarrier!.position);
    if (reset || _lastAdvanceAt == null) {
      _lastAdvanceAt = now;
      final checkpoint = Duration(seconds: _lastCheckpoint);
      _lastClockPosition = position > checkpoint ? position : checkpoint;
      _waitingForClock = false;
    } else if (position > _lastClockPosition) {
      // Buffering and pause notifications may reuse that position later.
      // Consume it now so a state change cannot count as fresh advancement.
      _lastClockPosition = position;
      if (value.isPlaying && !value.isBuffering) {
        _lastAdvanceAt = now;
        _waitingForClock = false;
      }
    }
    final idle = now - _lastAdvanceAt!;
    if (idle >= const Duration(seconds: 25)) {
      // Keep a valid short interval after the last five-second checkpoint.
      unawaited(_save());
      _fail(
        _generation,
        PlaybackStage.stall,
        evidence: _snapshot(backend, value),
      );
      return;
    }
    _waitingForClock = idle >= const Duration(seconds: 5);
    final next = Duration(seconds: _waitingForClock ? 25 : 5) - idle;
    final token = _generation;
    _clockTimer?.cancel();
    _clockTimer = Timer(next, () {
      if (!_current(token) || _backend != backend) return;
      final wasWaiting = _waitingForClock;
      final value = backend.value;
      _recordEvidence(
        PlaybackEvidenceTrigger.watchdog,
        snapshot: _snapshot(backend, value),
      );
      _sampleClock(value);
      _watchClock(value);
      if (_error == null && wasWaiting != _waitingForClock) notifyListeners();
    });
  }

  static const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
  double _speed = 1;
  double get speed => _speed;
  double _desiredSpeed = 1;
  bool _restoringSpeed = false;
  bool _starting = false;
  Future<void>? _startupPause;
  bool _speedPending = false;
  bool _resumeAfterSpeed = false;
  int _speedRequest = 0;
  bool get speedPending => _speedPending;
  bool get canCancelSpeed => _speedPending || _resumeAfterSpeed;
  String? _speedNotice;
  String? get speedNotice =>
      _speedNotice ?? (_resumeAfterSpeed ? '倍速确认后继续播放' : null);

  Future<void> changeSpeed(double speed) async {
    if (!speeds.contains(speed) || _speedPending || _disposed || _loading) {
      return;
    }
    final backend = _backend;
    _restoringSpeed = false;
    if (backend == null || _starting || !backend.value.isPlaying) {
      _desiredSpeed = speed;
      _speedNotice = speed == _speed ? null : '恢复播放后应用 $speed×';
      notifyListeners();
      return;
    }
    await _setSpeed(backend, speed, restoring: false);
  }

  // video_player applies a cached speed inside play(). Start a new decoder
  // at 1x and keep unconfirmed requests out of the native play operation.
  Future<void> _start(PlaybackBackend backend) async {
    if (_speedPending) {
      _resumeAfterSpeed = !playing;
      return;
    }
    _starting = true;
    try {
      await backend.play();
    } finally {
      if (_backend == backend) _starting = false;
    }
  }

  Future<void> _applyDesiredSpeed(int token) async {
    final backend = _backend;
    if (!_current(token) ||
        backend == null ||
        _starting ||
        !playing ||
        _speedPending ||
        _desiredSpeed == _speed) {
      return;
    }
    await _setSpeed(backend, _desiredSpeed, restoring: _restoringSpeed);
  }

  Future<void> _setSpeed(
    PlaybackBackend backend,
    double speed, {
    required bool restoring,
  }) {
    final token = _generation;
    final request = ++_speedRequest;
    bool active() =>
        _current(token) && _backend == backend && request == _speedRequest;
    void finish(String? notice) {
      final resume = _resumeAfterSpeed;
      _resumeAfterSpeed = false;
      _speedPending = false;
      _speedNotice = notice;
      _recordEvidence(PlaybackEvidenceTrigger.command);
      notifyListeners();
      unawaited(_updateSystemMediaState(force: true));
      if (resume && active() && _autoplay && !_hidden && !playing) {
        unawaited(play());
      }
    }

    _speedPending = true;
    _speedNotice = null;
    _recordEvidence(PlaybackEvidenceTrigger.command);
    notifyListeners();
    // A timeout does not cancel the plugin call. Keep its eventual answer
    // tied to this decoder and avoid displaying an unconfirmed rate.
    final result = Future<void>.sync(() => backend.setSpeed(speed)).then<void>(
      (_) {
        if (!active()) return;
        _speed = _desiredSpeed = speed;
        _sampleClock(backend.value);
        finish(null);
      },
      onError: (Object _) async {
        if (!active()) return;
        // The plugin publishes the requested speed before the native result.
        // Reset its cache too, or a later play() retries the rejected rate.
        _desiredSpeed = _speed;
        try {
          await backend.setSpeed(_speed);
        } catch (_) {
          // A failed rate change must not tear down a working decoder.
        }
        if (!active()) return;
        finish(restoring ? '倍速恢复失败，请重新选择' : '当前播放器不支持此倍速');
      },
    );
    return result.timeout(
      _deadline,
      onTimeout: () {
        if (!active()) return;
        _speedNotice = '倍速设置超时，正在等待播放器确认';
        notifyListeners();
      },
    );
  }

  bool autoNext = false;
  bool _wasComplete = false;
  Future<void> _saving = Future.value();

  Episode? get episode => _episode;
  bool get playing => _error == null && (_backend?.value.isPlaying ?? false);
  bool get loading => _loading;
  String? get error => _error;
  String? get saveError => _saveError;
  String? get temporaryNotice => _temporaryNotices[episode?.id];
  bool get canRetrySave => _unsaved.isNotEmpty;
  int get generation => _generation;
  int get position => _backend?.value.position.inSeconds ?? 0;
  int get positionMilliseconds => _backend?.value.position.inMilliseconds ?? 0;
  bool get buffering => _backend?.value.isBuffering ?? false;
  int get duration => _backend?.value.duration.inSeconds ?? 0;
  Widget get surface => _loading || _backend == null || _error != null
      ? const SizedBox.shrink()
      : _backend!.surface;

  bool _current(int token) => !_disposed && token == _generation;

  Future<void> _save() {
    final id = episode?.id;
    final revision = _sessionRevision;
    final value = _backend?.value;
    if (id == null ||
        revision == null ||
        value == null ||
        !value.isInitialized ||
        _loading ||
        _seekPending ||
        value.hasError) {
      return _saving;
    }
    // A native clock sample may briefly precede the completed seek. Only an
    // explicit rewind, restart or completion may lower the saved checkpoint.
    if (value.isCompleted) _seekBarrier = null;
    _sampleClock(value);
    final seconds = value.isCompleted
        ? 0
        : (_seekBarrier?.position ?? position).clamp(_lastCheckpoint, duration);
    _lastCheckpoint = seconds;
    if (_temporaryNotices.containsKey(id)) {
      return _saving = _temporary!
          .saveProgressForSession(id, seconds, revision, preserveOrder: true)
          .then<void>((_) {});
    }
    return _writeProgress(id, seconds, revision);
  }

  Future<void> retrySaves() async {
    for (final entry in _unsaved.entries.toList()) {
      if (identical(_unsaved[entry.key], entry.value)) {
        await _writeProgress(
          entry.key,
          entry.value.seconds,
          entry.value.revision,
          preserveOrder: true,
        );
      }
    }
  }

  Future<void> _writeProgress(
    String id,
    int seconds,
    int revision, {
    bool preserveOrder = false,
  }) {
    final last = _unsaved[id];
    if (last?.seconds != seconds ||
        last?.revision != revision ||
        last?.preserveOrder != preserveOrder) {
      _unsaved[id] = _PendingProgress(seconds, revision, preserveOrder);
    }
    final write = _writing[id] ??= _drainProgress(id);
    return _saving = write;
  }

  // One write in flight per episode. A new checkpoint replaces only the
  // queued value, including an explicit rewind or end-of-episode reset.
  Future<void> _drainProgress(String id) async {
    try {
      while (true) {
        final pending = _unsaved[id];
        if (pending == null) return;
        bool saved;
        try {
          saved = await Future<bool>.sync(
            () => _library.saveProgressForSession(
              id,
              pending.seconds,
              pending.revision,
              preserveOrder: pending.preserveOrder,
            ),
          );
        } catch (error) {
          _saveError = switch (error) {
            FileSystemException() => '观看进度保存失败，${libraryFailureMessage(error)}',
            NewerLibraryVersion() => error.message,
            _ => '观看进度保存失败，请检查存储空间',
          };
          if (identical(_unsaved[id], pending)) return;
          if (!_disposed) notifyListeners();
          continue;
        }
        if (!identical(_unsaved[id], pending)) continue;
        _unsaved.remove(id);
        if (!saved) {
          _saveError = '此剧集已由其他窗口接管，请重新打开以读取最新进度';
        } else if (_unsaved.isEmpty) {
          _saveError = null;
        }
      }
    } finally {
      _writing.remove(id);
      if (!_disposed) notifyListeners();
    }
  }

  void _onEvent() {
    final token = _generation;
    final backend = _backend;
    final value = backend?.value;
    if (_disposed || value == null) return;
    final snapshot = _snapshot(backend, value);
    _recordEvidence(PlaybackEvidenceTrigger.callback, snapshot: snapshot);
    if (value.hasError) {
      assert(() {
        debugPrint('Native playback failure during decoder callback');
        return true;
      }());
      _fail(token, PlaybackStage.callback, evidence: snapshot);
      return;
    }
    if (_systemMediaSessionActive &&
        _lastSystemMediaPlaying != value.isPlaying) {
      unawaited(_updateSystemMediaState());
    }
    if (_loading || !value.isInitialized) return;
    if (_seekPending) {
      notifyListeners();
      return;
    }
    _sampleClock(value);
    _watchClock(value);
    if (_error != null) return;
    if (!_introSkipped) {
      final target = _skipRange.targetIntro(position);
      if (target != null) {
        _introSkipped = true;
        unawaited(seek(target));
        return;
      }
    }
    if (!_outroSkipped) {
      final target = _skipRange.targetOutro(duration, position);
      if (target != null) {
        _outroSkipped = true;
        unawaited(seek(target));
        return;
      }
    }
    final completedNow = !_wasComplete && value.isCompleted;
    _wasComplete = value.isCompleted;
    final checkpoint = _seekBarrier?.position ?? position;
    if (completedNow ||
        (!value.isCompleted && (checkpoint - _lastCheckpoint).abs() >= 5)) {
      unawaited(_save());
    }
    notifyListeners();
    if (completedNow &&
        _current(token) &&
        !isOfflineFile &&
        autoNext &&
        !_hidden &&
        _autoplay) {
      scheduleMicrotask(() {
        if (_current(token) && _autoplay && !_hidden && autoNext) {
          unawaited(next());
        }
      });
    }
  }

  Future<bool> _release() {
    _stopClockWatch();
    _seekRequest++;
    _seekPending = false;
    _startupPause = null;
    _resumeAfterSpeed = false;
    // A timeout ends a caller's wait, never the underlying disposal.
    final inFlight = _releasing;
    if (inFlight != null) return inFlight;
    final backend = _backend ?? _releaseFailed;
    if (backend == null) return Future.value(true);
    final listener = _backendListener;
    if (_backend != null && listener != null) backend.removeListener(listener);
    _backendListener = null;
    _backend = null;
    _backendSequence = null;
    _releaseFailed = null;
    return _releasing = Future<void>.microtask(backend.dispose)
        .then(
          (_) => true,
          onError: (Object _) {
            _releaseFailed = backend;
            return false;
          },
        )
        .whenComplete(() {
          _releasing = null;
        });
  }

  PlaybackOrigin get _origin {
    if (isOfflineFile) return PlaybackOrigin.download;
    final current = _episode!;
    if (current.remoteId == null) return PlaybackOrigin.asset;
    if (current.id.startsWith('hg-') || current.sourceId == 'hongguo') {
      return PlaybackOrigin.hongguo;
    }
    return current.sourceId == 'blender'
        ? PlaybackOrigin.blender
        : PlaybackOrigin.online;
  }

  void _recordFailure(
    PlaybackStage stage,
    PlaybackFailureKind kind, {
    PlaybackStage? triggerStage,
    PlaybackReadEvidence? readFailure,
    PlaybackEvidenceSnapshot? evidence,
  }) {
    _recordEvidence(PlaybackEvidenceTrigger.failure, snapshot: evidence);
    _updateEvidence(
      PlaybackAttemptOutcome.failed,
      stage: stage,
      triggerStage: triggerStage ?? stage,
      kind: kind,
      readFailure: readFailure,
    );
    _lastFailureSummary = playbackFailureSummary(
      origin: _origin,
      stage: stage,
      kind: kind,
      elapsed: _elapsed() - _attemptStart,
      resumed: _resumed,
      clockAdvanced: _clockAdvanced,
    );
  }

  String _failureMessage(PlaybackStage stage, PlaybackFailureKind kind) {
    if (stage == PlaybackStage.stall) {
      return isOfflineFile ? '下载文件播放已停滞，请重试或返回' : '播放长时间没有前进，请重试或返回';
    }
    final detail = stage == PlaybackStage.callback
        ? '播放器报错，原因未知'
        : '${stage.label}${kind == PlaybackFailureKind.timeout ? '超时' : '失败'}';
    if (isOfflineFile) return '下载文件无法播放，$detail，请检查文件或重新下载';
    return '片源无法播放，$detail，请重试或返回';
  }

  void _fail(
    int token,
    PlaybackStage stage, {
    PlaybackFailureKind kind = PlaybackFailureKind.unknown,
    String? message,
    PlaybackEvidenceSnapshot? evidence,
  }) {
    if (!_current(token) || _error != null) return;
    final triggerStage = stage;
    PlaybackReadEvidence? readFailure;
    // A cancelled request or an optional preload is not a playback failure.
    // Read evidence matters only when this same decoder is failing as well.
    final backend = _backend;
    if (backend is _ProxiedBackend &&
        kind == PlaybackFailureKind.unknown &&
        (stage == PlaybackStage.callback ||
            stage == PlaybackStage.initialize ||
            stage == PlaybackStage.play ||
            stage == PlaybackStage.stall)) {
      final failure = backend._route.readFailure;
      if (failure != null) {
        readFailure = failure == MediaReadFailure.timeout
            ? PlaybackReadEvidence.timeout
            : PlaybackReadEvidence.interrupted;
        stage = PlaybackStage.read;
        kind = failure == MediaReadFailure.timeout
            ? PlaybackFailureKind.timeout
            : PlaybackFailureKind.connection;
      }
    }
    _recordFailure(
      stage,
      kind,
      triggerStage: triggerStage,
      readFailure: readFailure,
      evidence: evidence,
    );
    _error = message ?? _failureMessage(stage, kind);
    _loading = false;
    _autoplay = false;
    _cancelPreparation();
    _release().ignore();
    unawaited(_deactivateSystemMediaSession());
    notifyListeners();
  }

  Future<ProgressSession?> _beginProgress(
    String id,
    int token, {
    bool startOver = false,
  }) async {
    bool isCurrent() => _current(token) && _backend != null && _error == null;
    void retireUnsavedSession() {
      if (!startOver || !isCurrent()) return;
      // A restart creates a new owner and atomically removes the old
      // checkpoint. Never retry a queued value from the retired owner.
      _unsaved.remove(id);
      if (_unsaved.isEmpty) _saveError = null;
    }

    if (_temporaryNotices.containsKey(id)) {
      final session = await _temporary!.beginProgressSession(
        id,
        isCurrent: isCurrent,
        resetProgress: startOver,
      );
      retireUnsavedSession();
      return session;
    }
    final previous = _unsaved[id];
    if (previous != null && !startOver) {
      await _writeProgress(
        id,
        previous.seconds,
        previous.revision,
        preserveOrder: true,
      );
      if (!isCurrent()) return null;
    }
    final pending = _unsaved[id];
    String reason;
    int? seconds;
    if (pending != null && !startOver) {
      // Reopening must not replace an outstanding disk retry with a new owner.
      reason = '上次进度尚未保存';
      seconds = pending.seconds;
    } else {
      try {
        final session = await _library.beginProgressSession(
          id,
          isCurrent: isCurrent,
          resetProgress: startOver,
        );
        retireUnsavedSession();
        return session;
      } on FileSystemException catch (error) {
        if (!isCurrent()) return null;
        reason = libraryFailureMessage(error);
        // If only the lock or write failed, another window may have committed
        // a fresher checkpoint than the one visible at startup.
        final snapshot = await Library.temporary(source: _library);
        seconds = startOver
            ? 0
            : snapshot.progress[id] ?? _library.progress[id];
        snapshot.dispose();
      }
    }
    if (!isCurrent()) return null;
    final memory = _temporary ?? await Library.temporary();
    if (!isCurrent()) {
      if (!identical(memory, _temporary)) memory.dispose();
      return null;
    }
    if (_temporary == null) {
      _temporary = memory;
      memory.addListener(() => _windowProgress.value = memory.progress);
    }
    _temporaryNotices[id] = '$reason。该集进度仅在本窗口有效';
    if (!startOver && seconds != null) await memory.saveProgress(id, seconds);
    if (!isCurrent()) return null;
    final session = await memory.beginProgressSession(
      id,
      isCurrent: isCurrent,
      resetProgress: startOver,
    );
    retireUnsavedSession();
    return session;
  }

  void _cancelPreparation({bool keepPrepared = false}) {
    _lineRequest++;
    _preloadingEpisodeId = null;
    _preloaded = null;
    if (keepPrepared) return;
    _discardPreparedDecoder();
  }

  void _discardPreparedDecoder() {
    final stale = _preparedBackend;
    _preparedBackend = null;
    _preparedEpisode = null;
    if (stale != null) Future<void>.sync(stale.dispose).ignore();
  }

  Future<MediaPlan> _resolve(Episode e, {String? lineId, int? quality}) async {
    if (_resolver case final resolver?) {
      final plan = await resolver.resolve(e, lineId: lineId, quality: quality);
      if (plan.episodeId != e.id) {
        throw const MediaResolutionFailure('播放地址与当前剧集不一致');
      }
      return plan;
    }
    if (e.mediaCandidates.isNotEmpty || lineId != null) {
      final candidate = chooseMediaCandidate(
        e.mediaCandidates,
        lineId: lineId,
        quality: quality,
      );
      if (candidate == null) {
        throw const MediaResolutionFailure('当前线路没有可用媒体');
      }
      return MediaPlan(
        episodeId: e.id,
        url: candidate.url,
        headers: candidate.headers,
        quality: candidate.quality,
        lineId: candidate.lineId,
        subtitleUrls: candidate.subtitleUrls,
      );
    }
    final url = await (e.id.startsWith('hg-')
        ? _hongguo.resolve(e)
        : _source.resolve(e));
    return MediaPlan(episodeId: e.id, url: url);
  }

  String? get _preferredLine =>
      _selectedLineId == 'default' ? null : _selectedLineId;

  int resumeSeconds(String id) => _temporaryNotices.containsKey(id)
      ? _windowProgress.value[id] ?? 0
      : _library.progress[id] ?? 0;

  Future<void> select(
    Episode e, {
    bool startOver = false,
    MediaPlan? plan,
    File? offlineFile,
  }) async {
    if (_disposed) return;
    final retry = _error != null && _episode?.id == e.id;
    final parentAttempt = retry ? _attempt : null;
    _endEvidence();
    if (_episode?.id != e.id || isOfflineFile != (offlineFile != null)) {
      _selectedLineId = 'default';
      _selectedQuality = null;
      _lineError = null;
      _introSkipped = false;
      _outroSkipped = false;
    }
    // A catalog refresh can replace an episode while keeping its public ID.
    // Consume the preloaded plan once and only for the original selection.
    final verified = plan?.episodeId == e.id
        ? plan
        : identical(_preloaded?.episode, e)
        ? _preloaded!.plan
        : null;
    final hasPrepared =
        offlineFile == null &&
        verified == null &&
        identical(_preparedEpisode, e) &&
        _preparedBackend != null;
    final token = ++_generation;
    _cancelPreparation(keepPrepared: hasPrepared);
    final saved = _save();
    final released = _release();
    _episode = e;
    _offlineFile = offlineFile;
    _pendingStartOver = startOver;
    _attemptStart = _elapsed();
    _resumed = !startOver && resumeSeconds(e.id) > 0;
    _attempt++;
    _parentAttempt = parentAttempt;
    _attemptBackend = null;
    _attemptGeneration = token;
    _attemptAction = retry
        ? PlaybackAttemptAction.retry
        : startOver
        ? PlaybackAttemptAction.restart
        : _resumed
        ? PlaybackAttemptAction.resume
        : PlaybackAttemptAction.start;
    _clockAdvanced = false;
    _clockBaseline = Duration.zero;
    _sessionRevision = null;
    _loading = true;
    _autoplay = !_hidden;
    _error = null;
    _lookupError = null;
    _speed = 1;
    _restoringSpeed = true;
    _starting = false;
    _speedPending = false;
    _speedNotice = null;
    _lastCheckpoint = 0;
    _seekBarrier = null;
    _wasComplete = false;
    _updateEvidence(PlaybackAttemptOutcome.loading);
    _recordEvidence(PlaybackEvidenceTrigger.command);
    notifyListeners();
    await saved;
    final ready = await released.timeout(_deadline, onTimeout: () => false);
    if (!_current(token)) return;
    if (!ready) {
      _recordFailure(
        PlaybackStage.release,
        _releaseFailed == null
            ? PlaybackFailureKind.timeout
            : PlaybackFailureKind.unknown,
      );
      _cancelPreparation();
      unawaited(_deactivateSystemMediaSession());
      _loading = _autoplay = false;
      _error = _releaseFailed is _VideoBackend
          ? '播放器释放失败，请重启应用'
          : '上一集未能释放，请稍后重试或重启应用';
      notifyListeners();
      return;
    }
    // A verified plan belongs only to this call. A retry must resolve afresh.
    MediaPlan? media;
    if (offlineFile == null && !hasPrepared && e.remoteId != null) {
      try {
        media =
            verified ??
            await _resolve(
              e,
              lineId: _preferredLine,
              quality: _selectedQuality,
            ).timeout(_deadline);
      } catch (error) {
        if (!_current(token)) return;
        _lookupError = error;
        final message = switch (error) {
          TimeoutException() => '获取播放地址超时，请检查网络后重试',
          _ when !e.id.startsWith('hg-') => '在线片源暂不可用，请重试或刷新片库',
          _ when hongguoUnavailable(error) => '首集试看暂不可用，请重试或返回详情前往红果官网',
          _ => '无法核实首集试看信息，请返回详情前往红果官网',
        };
        _fail(
          token,
          PlaybackStage.resolve,
          kind: _failureKind(error),
          message: message,
        );
        return;
      }
      if (!_current(token)) return;
    }
    var stage = offlineFile == null ? PlaybackStage.open : PlaybackStage.file;
    try {
      final prepared = hasPrepared ? _preparedBackend : null;
      if (prepared != null) {
        _preparedBackend = null;
        _preparedEpisode = null;
      }
      final PlaybackBackend backend;
      if (offlineFile != null) {
        final type = await FileSystemEntity.type(
          offlineFile.path,
          followLinks: false,
        );
        if (type != FileSystemEntityType.file ||
            await offlineFile.length() == 0) {
          _fail(
            token,
            stage,
            kind: PlaybackFailureKind.missing,
            message: '下载文件已丢失或损坏，请重新下载',
          );
          return;
        }
        if (!_current(token)) return;
        backend = _fileFactory(offlineFile);
      } else {
        backend =
            prepared ??
            (media == null
                ? _factory(e)
                : await _networkBackend(media.url, media.headers));
      }
      // Opening a relay can await a socket bind. Never publish an obsolete
      // decoder into the current slot, even briefly, or release its successor.
      if (!_current(token)) {
        await backend.dispose();
        return;
      }
      _backend = backend;
      _backendSequence = _backendSequences[backend] ??= ++_nextBackendSequence;
      _attemptBackend = _backendSequence;
      _backendListener = () {
        if (_current(token) && identical(_backend, backend)) _onEvent();
      };
      backend.addListener(_backendListener!);
      _recordEvidence(PlaybackEvidenceTrigger.command);
      stage = PlaybackStage.initialize;
      if (prepared == null) await backend.initialize().timeout(_deadline);
      if (!_current(token) || _backend != backend) return;
      final initial = backend.value;
      if (!initial.isInitialized ||
          initial.hasError ||
          initial.duration <= Duration.zero) {
        assert(() {
          debugPrint('Invalid native player initialization');
          return true;
        }());
        _fail(token, stage);
        return;
      }
      final resumeHint = startOver ? 0 : resumeSeconds(e.id);
      _resumed = resumeHint > 0 && resumeHint < duration;
      if (_resumed) {
        stage = PlaybackStage.restore;
        await backend.seekTo(Duration(seconds: resumeHint)).timeout(_deadline);
        if (!_current(token) || _backend != backend) return;
        _lastCheckpoint = resumeHint;
      }
      final startImmediately = _autoplay && !_hidden;
      if (startImmediately) {
        stage = PlaybackStage.play;
        await _start(backend).timeout(_deadline);
        if (!_current(token) || _backend != backend) return;
        if (!backend.value.isPlaying && _startupPause == null) {
          throw StateError('播放器未能开始播放');
        }
        if (!_autoplay) {
          await pause();
          if (!_current(token) || _backend != backend) return;
        }
      }
      unawaited(_activateSystemMediaSession());
      late ProgressSession session;
      try {
        final started = await _beginProgress(e.id, token, startOver: startOver);
        if (started == null) return;
        session = started;
      } on ProgressSessionCancelled {
        return;
      } catch (error) {
        if (!_current(token) || _backend != backend) return;
        assert(() {
          debugPrint(
            'Unable to begin playback progress session: ${error.runtimeType}',
          );
          return true;
        }());
        _fail(
          token,
          PlaybackStage.progress,
          kind: _failureKind(error),
          message: error is NewerLibraryVersion
              ? error.message
              : '观看进度读取失败，请重试',
        );
        return;
      }
      if (!_current(token) || _backend != backend) return;
      _sessionRevision = session.revision;
      _pendingStartOver = false;
      if (_unsaved.isEmpty) _saveError = null;
      final resume = session.seconds;
      _resumed = resume > 0 && resume < duration;
      if (resume != resumeHint && resume >= 0 && resume < duration) {
        stage = PlaybackStage.restore;
        await backend.seekTo(Duration(seconds: resume)).timeout(_deadline);
        if (!_current(token) || _backend != backend) return;
      }
      _lastCheckpoint = resume >= 0 && resume < duration ? resume : 0;
      _clockBaseline = Duration(seconds: _lastCheckpoint);
      // A pause can arrive after native play but before the locked progress
      // claim completes. Finish that command before publishing a ready player.
      final startupPause = _startupPause;
      if (startupPause != null) {
        await startupPause;
        if (!_current(token) || _backend != backend) return;
        _startupPause = null;
      }
      _loading = false;
      _updateEvidence(PlaybackAttemptOutcome.ready);
      _recordEvidence(PlaybackEvidenceTrigger.command);
      _watchClock(backend.value, reset: true);
      if (startupPause != null && !_autoplay) {
        await _save();
      } else if (_autoplay &&
          !_hidden &&
          (!startImmediately || startupPause != null)) {
        // Play may arrive during registration after autoplay was suppressed
        // while initializing, before there was a native player to pause.
        await play();
      } else if (_autoplay && !_hidden) {
        await _applyDesiredSpeed(token);
      }
      if (!_current(token) || _backend != backend) return;
      unawaited(_updateSystemMediaState(force: true));
      notifyListeners();
    } on _RelayOpenFailure catch (error) {
      _fail(token, PlaybackStage.relay, kind: error.kind);
    } catch (error) {
      if (!_current(token)) return;
      assert(() {
        debugPrint('Native player $stage failed: ${error.runtimeType}');
        return true;
      }());
      _fail(token, stage, kind: _failureKind(error));
    }
  }

  Future<void> _prepare(
    Episode e, {
    required bool Function() active,
    String? lineId,
    int? quality,
  }) async {
    if (!active()) return;
    final media = e.remoteId == null
        ? null
        : await _resolve(
            e,
            lineId: lineId,
            quality: quality,
          ).timeout(_deadline);
    if (!active()) return;
    final candidate = media == null
        ? _factory(e)
        : await _networkBackend(media.url, media.headers);
    var retained = false;
    try {
      if (!active()) return;
      await candidate.initialize().timeout(_deadline);
      if (!active()) return;
      final value = candidate.value;
      if (!value.isInitialized ||
          value.hasError ||
          value.duration <= Duration.zero) {
        throw const MediaResolutionFailure('线路播放器无法初始化');
      }
      final previous = _preparedBackend;
      _preparedBackend = candidate;
      _preparedEpisode = e;
      retained = true;
      if (previous != null && !identical(previous, candidate)) {
        Future<void>.sync(previous.dispose).ignore();
      }
    } finally {
      if (!retained) await candidate.dispose();
    }
  }

  Future<void> selectLine(String lineId, {int? quality}) async {
    final current = episode;
    if (current == null ||
        current.remoteId == null ||
        isOfflineFile ||
        _disposed ||
        _loading ||
        lineId.trim().isEmpty) {
      return;
    }
    if (lineId == _selectedLineId && quality == _selectedQuality) return;
    final token = _generation;
    final wasPreloading = preloading;
    _cancelPreparation();
    final request = _lineRequest;
    if (wasPreloading) notifyListeners();
    bool active() => _current(token) && request == _lineRequest;
    try {
      await _prepare(current, active: active, lineId: lineId, quality: quality);
    } catch (error) {
      if (!active()) return;
      _lineError = error is MediaResolutionFailure
          ? error.message
          : '切换线路失败，请重试';
      notifyListeners();
      return;
    }
    if (!active()) return;
    _lineError = null;
    _selectedLineId = lineId;
    _selectedQuality = quality;
    await select(current);
  }

  Future<void> preload(Episode e) async {
    if (_disposed ||
        _loading ||
        _error != null ||
        isOfflineFile ||
        preloading ||
        episode == null ||
        episode?.id == e.id ||
        identical(_preloaded?.episode, e) ||
        identical(_preparedEpisode, e)) {
      return;
    }
    final token = _generation;
    final lineRequest = _lineRequest;
    bool active() =>
        _current(token) &&
        lineRequest == _lineRequest &&
        _preloadingEpisodeId == e.id;
    _preloaded = null;
    _preloadingEpisodeId = e.id;
    notifyListeners();
    try {
      // Concurrent WinHTTP decoders can block the active loopback stream.
      // Resolve metadata now, then open the route after the old player exits.
      if (!_preloadNetworkDecoder && e.remoteId != null) {
        if (!active()) return;
        _discardPreparedDecoder();
        final plan = await _resolve(
          e,
          lineId: _preferredLine,
          quality: _selectedQuality,
        ).timeout(_deadline);
        if (active()) _preloaded = (episode: e, plan: plan);
        return;
      }
      await _prepare(
        e,
        active: active,
        lineId: _preferredLine,
        quality: _selectedQuality,
      );
    } catch (_) {
      // Preloading is optional. Selecting the episode can resolve it afresh.
    } finally {
      if (active()) {
        _preloadingEpisodeId = null;
        notifyListeners();
      }
    }
  }

  Future<void> _activateSystemMediaSession() {
    if (!_systemMediaSession.supportsBackgroundAudio) {
      return Future<void>.value();
    }
    if (_systemMediaSessionActive) {
      return _updateSystemMediaState(force: true);
    }
    final pending = _systemMediaSessionActivation;
    if (pending != null) return pending;
    final activation = _startSystemMediaSession();
    _systemMediaSessionActivation = activation;
    return activation.whenComplete(() {
      if (identical(_systemMediaSessionActivation, activation)) {
        _systemMediaSessionActivation = null;
      }
    });
  }

  Future<void> _startSystemMediaSession() async {
    try {
      await _systemMediaSession.activate(handleSystemCommand);
      _systemMediaSessionActive = true;
      if (_disposed || episode == null || _backend == null) {
        await _deactivateSystemMediaSession();
        return;
      }
      await _updateSystemMediaState(force: true);
    } catch (error) {
      assert(() {
        debugPrint('System media session unavailable: ${error.runtimeType}');
        return true;
      }());
      _systemMediaSessionActive = false;
    }
  }

  Future<void> _updateSystemMediaState({bool force = false}) async {
    if (!_systemMediaSessionActive) return;
    final token = _generation;
    final current = episode;
    final backend = _backend;
    if (current == null || backend == null) return;
    if (!force && _lastSystemMediaPlaying == backend.value.isPlaying) return;
    Drama? show;
    for (final item in _catalog.items) {
      if (item.episodes.any((candidate) => candidate.id == current.id)) {
        show = item;
        break;
      }
    }
    try {
      _lastSystemMediaPlaying = backend.value.isPlaying;
      await _systemMediaSession.update(
        SystemMediaSnapshot(
          title: current.title,
          album: show?.title ?? '星屿剧场',
          position: backend.value.position,
          duration: backend.value.duration,
          speed: backend.value.playbackSpeed,
          playing: backend.value.isPlaying,
        ),
      );
    } catch (_) {
      if (!_current(token) || _backend != backend) return;
      _lastSystemMediaPlaying = null;
      await _deactivateSystemMediaSession();
    }
  }

  Future<void> _deactivateSystemMediaSession() async {
    if (!_systemMediaSessionActive) return;
    _systemMediaSessionActive = false;
    _lastSystemMediaPlaying = null;
    try {
      await _systemMediaSession.deactivate();
    } catch (_) {
      // The decoder and progress lifecycle must finish even if OS cleanup fails.
    }
  }

  Future<void> handleSystemCommand(
    PlaybackCommand command, {
    Duration? position,
  }) async {
    switch (command) {
      case PlaybackCommand.play:
        _hidden = false;
        await play();
      case PlaybackCommand.pause:
        await pause();
      case PlaybackCommand.stop:
        await close();
      case PlaybackCommand.seekBack:
        await seek((this.position - 5).clamp(0, duration).toInt());
      case PlaybackCommand.seekForward:
        await seek((this.position + 5).clamp(0, duration).toInt());
      case PlaybackCommand.seekTo:
        if (position != null) await seek(position.inSeconds);
      case PlaybackCommand.previous:
        _hidden = false;
        await previous();
      case PlaybackCommand.next:
        _hidden = false;
        await next();
    }
  }

  Future<void> _run(
    PlaybackStage stage,
    Future<void> Function(PlaybackBackend backend) operation, {
    bool save = false,
    bool duringStartup = false,
    bool Function()? isActive,
  }) async {
    final backend = _backend;
    if (_disposed || (_loading && !duringStartup) || backend == null) return;
    final token = _generation;
    _recordEvidence(PlaybackEvidenceTrigger.command);
    try {
      await operation(backend).timeout(_deadline);
    } catch (error) {
      if (!_current(token) ||
          _backend != backend ||
          isActive?.call() == false) {
        return;
      }
      assert(() {
        debugPrint('Native player control failed: ${error.runtimeType}');
        return true;
      }());
      _fail(token, stage, kind: _failureKind(error));
      return;
    }
    if (!_current(token) || _backend != backend || isActive?.call() == false) {
      return;
    }
    _recordEvidence(PlaybackEvidenceTrigger.command);
    _watchClock(backend.value);
    final saved = save ? _save() : null;
    notifyListeners();
    unawaited(_updateSystemMediaState(force: true));
    await saved;
  }

  Future<void> play() async {
    final current = episode;
    if (current == null || _disposed || _hidden) return;
    if (_error != null) {
      return select(
        current,
        offlineFile: _offlineFile,
        startOver: _pendingStartOver,
      );
    }
    final token = _generation;
    _autoplay = true;
    if (_loading) return;
    await _run(PlaybackStage.play, (backend) async {
      if (backend.value.isCompleted ||
          backend.value.position >= backend.value.duration) {
        _seekBarrier = null;
        _lastCheckpoint = 0;
        _clockBaseline = Duration.zero;
        await backend.seekTo(Duration.zero);
      }
      if (_backend == backend && _autoplay && !_hidden) await _start(backend);
    });
    await _applyDesiredSpeed(token);
  }

  Future<void> pause() async {
    _autoplay = false;
    _stopClockWatch(notify: true);
    _resumeAfterSpeed = false;
    if (_loading) {
      if (_starting || !playing) return;
      return _startupPause ??= _run(
        PlaybackStage.pause,
        (backend) => backend.pause(),
        duringStartup: true,
      );
    }
    await _run(PlaybackStage.pause, (backend) => backend.pause(), save: true);
  }

  void cancelSpeedChange() {
    if (!_speedPending && !_resumeAfterSpeed) return;
    _speedRequest++;
    _resumeAfterSpeed = false;
    _speedPending = false;
    _autoplay = false;
    _stopClockWatch();
    _speedNotice = '已取消倍速操作';
    final backend = _backend;
    if (backend != null && backend.value.isPlaying) {
      unawaited(backend.pause());
    }
    notifyListeners();
  }

  Future<void> seek(int seconds) {
    final request = ++_seekRequest;
    return _run(
      PlaybackStage.seek,
      (backend) async {
        final target = seconds.clamp(0, duration).toInt();
        final token = _generation;
        bool active() =>
            _current(token) && _backend == backend && request == _seekRequest;
        if ((_seekBarrier?.position ?? position) != _lastCheckpoint) {
          unawaited(_save());
        }
        _seekPending = true;
        _recordEvidence(PlaybackEvidenceTrigger.command);
        _stopClockWatch(notify: true);
        try {
          await backend.seekTo(Duration(seconds: target));
          if (!active()) return;
          _lastCheckpoint = target;
          _clockBaseline = Duration(seconds: target);
          _seekBarrier = _SeekBarrier(
            target,
            _elapsed(),
            _effectiveRate(backend.value),
          );
        } catch (_) {
          // An obsolete seek must not fail a later command on the same decoder.
          if (active()) rethrow;
        } finally {
          if (active()) {
            _seekPending = false;
            _watchClock(backend.value, reset: true);
          }
        }
      },
      save: true,
      isActive: () => request == _seekRequest,
    );
  }

  Future<void> next() async {
    final current = episode;
    if (current == null || isOfflineFile) return;
    for (final show in _catalog.items) {
      final index = show.episodes.indexWhere((e) => e.id == current.id);
      if (index < 0) continue;
      if (index + 1 < show.episodes.length) {
        await select(show.episodes[index + 1]);
      }
      return;
    }
  }

  Future<void> previous() async {
    final current = episode;
    if (current == null || isOfflineFile) return;
    for (final show in _catalog.items) {
      final index = show.episodes.indexWhere((e) => e.id == current.id);
      if (index < 0) continue;
      if (index > 0) await select(show.episodes[index - 1]);
      return;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _hidden = false;
      _foreground = true;
      final backend = _backend;
      if (backend != null) _watchClock(backend.value, reset: true);
    } else if (state != AppLifecycleState.inactive) {
      _hidden = true;
      _foreground = false;
      _stopClockWatch(notify: true);
      if (_loading && !playing) {
        _autoplay = false;
      } else if (!_systemMediaSessionActive || !playing) {
        unawaited(pause());
      }
    }
    _recordEvidence(PlaybackEvidenceTrigger.command);
  }

  Future<void> close() async {
    if (_disposed) return;
    _endEvidence();
    final token = ++_generation;
    _cancelPreparation();
    final saved = _save();
    final released = _release();
    _episode = null;
    _offlineFile = null;
    _pendingStartOver = false;
    _sessionRevision = null;
    _loading = _autoplay = false;
    _error = null;
    _lookupError = null;
    _lineError = null;
    _speedPending = false;
    _speedNotice = null;
    notifyListeners();
    await saved;
    await released.timeout(_deadline, onTimeout: () => false);
    if (_current(token)) await _deactivateSystemMediaSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _lastFailureSummary = null;
    _evidence.clear();
    _generation++;
    _cancelPreparation();
    unawaited(_save());
    _temporary?.dispose();
    _windowProgress.dispose();
    _release().ignore();
    _deactivateSystemMediaSession().ignore();
    mediaProxy?.close().ignore();
    super.dispose();
  }
}
