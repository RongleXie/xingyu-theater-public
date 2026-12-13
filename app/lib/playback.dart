import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'catalog.dart';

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

class _VideoBackend implements PlaybackBackend {
  _VideoBackend(Episode episode) : _controller = _open(episode.asset);

  final VideoPlayerController _controller;

  static VideoPlayerController _open(String asset) {
    // Playback owns app lifecycle pauses. Prevent the plugin from independently
    // resuming a clip after a phone or TV pause while the app was hidden.
    final options = VideoPlayerOptions(allowBackgroundPlayback: true);
    if (Platform.isWindows) {
      // video_player_win is registered by Flutter's generated plugin registrant.
      final root = File(Platform.resolvedExecutable).parent.path;
      final file = File('$root/data/flutter_assets/$asset');
      assert(() {
        debugPrint('Native player input: $asset (${file.lengthSync()} bytes)');
        return true;
      }());
      return VideoPlayerController.file(file, videoPlayerOptions: options);
    }
    return VideoPlayerController.asset(asset, videoPlayerOptions: options);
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
  Future<void> dispose() => _controller.dispose();
}

/// The TV and its paired remote both operate this one playback session.
class Playback extends ChangeNotifier with WidgetsBindingObserver {
  Playback(
    this._library,
    this._catalog, {
    PlaybackBackend Function(Episode)? factory,
  }) : _factory = factory ?? _VideoBackend.new {
    WidgetsBinding.instance.addObserver(this);
  }

  final Library _library;
  final Catalog _catalog;
  final PlaybackBackend Function(Episode) _factory;
  static const _deadline = Duration(seconds: 15);
  PlaybackBackend? _backend;
  Episode? _episode;
  int _generation = 0;
  bool _disposed = false;
  bool _hidden = false;
  bool _loading = false;
  bool _autoplay = false;
  String? _error;
  String? _saveError;
  final _unsaved = <String, int>{};
  Future<bool> _releasing = Future.value(true);
  String get phase => _error != null
      ? 'failed'
      : _loading
      ? 'loading'
      : episode == null
      ? 'idle'
      : playing
      ? 'playing'
      : 'paused';
  int _lastCheckpoint = 0;
  static const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
  double _speed = 1;
  double get speed => _speed;
  bool _speedBusy = false;
  Future<void> changeSpeed(double speed) async {
    if (!speeds.contains(speed) || _speedBusy || _disposed) return;
    final backend = _backend;
    if (backend != null && _loading) return;
    _speedBusy = true;
    try {
      await backend?.setSpeed(speed).timeout(_deadline);
      if (!_disposed && backend == _backend) {
        _speed = speed;
        notifyListeners();
      }
    } finally {
      _speedBusy = false;
    }
  }

  bool autoNext = false;
  bool _wasComplete = false;
  Future<void> _saving = Future.value();

  Episode? get episode => _episode;
  bool get playing => _error == null && (_backend?.value.isPlaying ?? false);
  bool get loading => _loading;
  String? get error => _error;
  String? get saveError => _saveError;
  int get generation => _generation;
  int get position => _backend?.value.position.inSeconds ?? 0;
  int get duration => _backend?.value.duration.inSeconds ?? 0;
  Widget get surface => _loading || _backend == null || _error != null
      ? const SizedBox.shrink()
      : _backend!.surface;

  bool _current(int token) => !_disposed && token == _generation;

  Future<void> _save() {
    final id = episode?.id;
    final value = _backend?.value;
    if (id == null ||
        value == null ||
        !value.isInitialized ||
        _loading ||
        value.hasError) {
      return _saving;
    }
    final seconds = value.isCompleted ? 0 : position;
    _lastCheckpoint = seconds;
    return _writeProgress(id, seconds);
  }

  Future<void> retrySaves() async {
    for (final entry in _unsaved.entries.toList()) {
      if (_unsaved[entry.key] == entry.value) {
        await _writeProgress(entry.key, entry.value);
      }
    }
  }

  Future<void> _writeProgress(String id, int seconds) {
    _saving = _library
        .saveProgress(id, seconds)
        .then<void>(
          (_) {
            _unsaved.remove(id);
            if (!_disposed && _unsaved.isEmpty && _saveError != null) {
              _saveError = null;
              notifyListeners();
            }
          },
          onError: (Object error) {
            if (!_disposed) {
              _unsaved[id] = seconds;
              final code = error is FileSystemException
                  ? error.osError?.errorCode
                  : null;
              _saveError = code == null
                  ? '观看进度保存失败，请检查存储空间'
                  : '观看进度保存失败（系统错误 $code）';
              notifyListeners();
            }
          },
        );
    return _saving;
  }

  void _onEvent() {
    final value = _backend?.value;
    if (_disposed || value == null) return;
    if (value.hasError) {
      assert(() {
        debugPrint("Native playback failure: ${value.errorDescription}");
        return true;
      }());
      _fail(_generation);
      return;
    }
    if (_loading || !value.isInitialized) return;
    final completedNow = !_wasComplete && value.isCompleted;
    _wasComplete = value.isCompleted;
    if (completedNow ||
        (!value.isCompleted && (position - _lastCheckpoint).abs() >= 5)) {
      unawaited(_save());
    }
    notifyListeners();
    if (completedNow && autoNext && !_hidden && _autoplay) {
      final token = _generation;
      scheduleMicrotask(() {
        if (_current(token) && _autoplay && !_hidden && autoNext) {
          unawaited(next());
        }
      });
    }
  }

  Future<bool> _release() {
    final backend = _backend;
    if (backend == null) return _releasing;
    _backend = null;
    backend.removeListener(_onEvent);
    // All selections must wait for disposal, even after a caller times out.
    return _releasing = Future<void>.microtask(backend.dispose)
        .then((_) => true, onError: (Object _) => false);
  }

  void _fail(int token) {
    if (!_current(token) || _error != null) return;
    _error = '片源无法播放，请重试或更换剧集';
    _loading = false;
    _autoplay = false;
    _release().ignore();
    notifyListeners();
  }

  Future<void> select(Episode e) async {
    if (_disposed) return;
    final token = ++_generation;
    final saved = _save();
    final released = _release();
    _episode = e;
    _loading = true;
    _autoplay = !_hidden;
    _error = null;
    _lastCheckpoint = 0;
    _wasComplete = false;
    notifyListeners();
    await saved;
    final ready = await released.timeout(_deadline, onTimeout: () => false);
    if (!_current(token)) return;
    if (!ready) {
      _loading = _autoplay = false;
      _error = '上一集未能释放，请稍后重试或重启应用';
      notifyListeners();
      return;
    }
    try {
      final backend = _factory(e);
      _backend = backend;
      backend.addListener(_onEvent);
      await backend.initialize().timeout(_deadline);
      if (!_current(token) || _backend != backend) return;
      final initial = backend.value;
      if (!initial.isInitialized ||
          initial.hasError ||
          initial.duration <= Duration.zero) {
        assert(() {
          debugPrint('Invalid native player initialization: $initial');
          return true;
        }());
        _fail(token);
        return;
      }
      final resume = _unsaved[e.id] ?? _library.progress[e.id] ?? 0;
      if (resume > 0 && resume < duration) {
        await backend.seekTo(Duration(seconds: resume)).timeout(_deadline);
        if (!_current(token) || _backend != backend) return;
        _lastCheckpoint = resume;
      }
      if (_speed != 1) {
        try {
          await backend.setSpeed(_speed).timeout(_deadline);
        } catch (_) {
          if (_current(token)) _speed = 1;
        }
        if (!_current(token) || _backend != backend) return;
      }
      _loading = false;
      if (_autoplay && !_hidden) await backend.play().timeout(_deadline);
      if (_current(token)) notifyListeners();
    } catch (error, stack) {
      assert(() {
        debugPrint("Native player operation failed: $error");
        debugPrintStack(stackTrace: stack);
        return true;
      }());
      _fail(token);
    }
  }

  Future<void> _run(
    Future<void> Function(PlaybackBackend backend) operation,
  ) async {
    final backend = _backend;
    if (_disposed || _loading || backend == null) return;
    final token = _generation;
    try {
      await operation(backend).timeout(_deadline);
      if (_current(token)) notifyListeners();
    } catch (error, stack) {
      assert(() {
        debugPrint("Native player operation failed: $error");
        debugPrintStack(stackTrace: stack);
        return true;
      }());
      _fail(token);
    }
  }

  Future<void> play() async {
    final current = episode;
    if (current == null || _disposed || _hidden) return;
    if (_error != null) return select(current);
    _autoplay = true;
    await _run((backend) async {
      if (backend.value.isCompleted ||
          backend.value.position >= backend.value.duration) {
        await backend.seekTo(Duration.zero);
      }
      if (_backend == backend && _autoplay && !_hidden) await backend.play();
    });
  }

  Future<void> pause() async {
    _autoplay = false;
    await _run((backend) async {
      await backend.pause();
      if (_backend == backend) await _save();
    });
  }

  Future<void> seek(int seconds) => _run((backend) async {
    final target = seconds.clamp(0, duration).toInt();
    await backend.seekTo(Duration(seconds: target));
    if (_backend == backend) await _save();
  });

  Future<void> next() async {
    final current = episode;
    if (current == null) return;
    for (final show in _catalog.items) {
      final index = show.episodes.indexWhere((e) => e.id == current.id);
      if (index < 0) continue;
      if (index + 1 < show.episodes.length) {
        await select(show.episodes[index + 1]);
      }
      return;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _hidden = false;
    } else if (state != AppLifecycleState.inactive) {
      _hidden = true;
      unawaited(pause());
    }
  }

  Future<void> close() async {
    if (_disposed) return;
    _generation++;
    final saved = _save();
    final released = _release();
    _episode = null;
    _loading = _autoplay = false;
    _error = null;
    notifyListeners();
    await saved;
    await released.timeout(_deadline, onTimeout: () => false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _generation++;
    unawaited(_save());
    _release().ignore();
    super.dispose();
  }
}
