import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum DownloadState { queued, downloading, paused, failed, completed }

@immutable
class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.episodeId,
    required this.url,
    required this.filePath,
    this.state = DownloadState.queued,
    this.bytes = 0,
    this.total = 0,
    this.error = '',
    this.updatedAt = 0,
  });

  final String id;
  final String episodeId;
  final Uri url;
  final String filePath;
  final DownloadState state;
  final int bytes;
  final int total;
  final String error;
  final int updatedAt;

  bool get completed => state == DownloadState.completed;
  bool get active =>
      state == DownloadState.queued || state == DownloadState.downloading;

  DownloadJob copyWith({
    DownloadState? state,
    int? bytes,
    int? total,
    String? error,
  }) => DownloadJob(
    id: id,
    episodeId: episodeId,
    url: url,
    filePath: filePath,
    state: state ?? this.state,
    bytes: bytes ?? this.bytes,
    total: total ?? this.total,
    error: error ?? this.error,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'episodeId': episodeId,
    'url': url.toString(),
    'filePath': filePath,
    'state': state.name,
    'bytes': bytes,
    'total': total,
    'error': error,
    'updatedAt': updatedAt,
  };

  factory DownloadJob.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final episodeId = json['episodeId'];
    final urlText = json['url'];
    final filePath = json['filePath'];
    if (id is! String ||
        episodeId is! String ||
        urlText is! String ||
        filePath is! String) {
      throw const FormatException('下载任务缺少标识或地址');
    }
    final url = Uri.tryParse(urlText);
    if (url == null || (url.scheme != 'http' && url.scheme != 'https')) {
      throw const FormatException('下载地址无效');
    }
    final stateText = json['state'] as String? ?? DownloadState.queued.name;
    final state = DownloadState.values.firstWhere(
      (value) => value.name == stateText,
      orElse: () => DownloadState.failed,
    );
    final bytes = json['bytes'] is int ? json['bytes'] as int : 0;
    final total = json['total'] is int ? json['total'] as int : 0;
    if (bytes < 0 || total < 0) throw const FormatException('下载进度无效');
    return DownloadJob(
      id: id,
      episodeId: episodeId,
      url: url,
      filePath: filePath,
      state: state,
      bytes: bytes,
      total: total,
      error: json['error'] as String? ?? '',
      updatedAt: json['updatedAt'] is int ? json['updatedAt'] as int : 0,
    );
  }
}

class DownloadStore extends ChangeNotifier {
  DownloadStore(this._file, {Directory? mediaDirectory})
    : _mediaDirectory = mediaDirectory ?? _file.absolute.parent;

  final File _file;
  final Directory _mediaDirectory;
  final _jobs = <String, DownloadJob>{};
  final _dirtyIds = <String>{};
  final _deletedIds = <String>{};
  Future<void> _tail = Future<void>.value();
  final _activeDownloads = <String, _ActiveDownload>{};
  bool _loaded = false;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  List<DownloadJob> get jobs => List.unmodifiable(_jobs.values);
  List<DownloadJob> get completed =>
      jobs.where((job) => job.completed).toList(growable: false);

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    if (!await _file.exists()) {
      _loaded = true;
      return;
    }
    final decoded = jsonDecode(await _file.readAsString());
    if (decoded is! Map ||
        decoded['version'] != 1 ||
        decoded['jobs'] is! List) {
      throw const FormatException('下载库版本无效');
    }
    _jobs.clear();
    for (final item in decoded['jobs'] as List) {
      if (item is Map) {
        final job = DownloadJob.fromJson(Map<String, Object?>.from(item));
        _validateMediaPath(job.filePath);
        _jobs[job.id] = job;
      }
    }
    for (final job in _jobs.values.toList()) {
      if (job.state != DownloadState.downloading) continue;
      final part = File(job.filePath + '.part');
      final bytes = await part.exists() ? await part.length() : job.bytes;
      _jobs[job.id] = job.copyWith(
        state: DownloadState.paused,
        bytes: bytes,
        error: '',
      );
      _dirtyIds.add(job.id);
    }
    if (_dirtyIds.isNotEmpty) await _write();
    _loaded = true;
    _notify();
  }

  Future<void> load() => _enqueue(_ensureLoaded);

  Future<void> pauseAll() async {
    final active = <String>{
      ..._activeDownloads.keys,
      for (final job in _jobs.values)
        if (job.state == DownloadState.downloading) job.id,
    };
    await Future.wait([for (final id in active) pause(id)]);
  }

  Future<void> flush() => _tail;

  Future<void> _write() async {
    await _file.parent.create(recursive: true);
    final lockFile = File(_file.path + '.lock');
    // The metadata directory can disappear during a paused transfer or
    // profile cleanup. Recreate it immediately before opening the lock as
    // well as before writing.
    await lockFile.parent.create(recursive: true);
    final lock = await lockFile.open(mode: FileMode.append);
    await lock.lock(FileLock.exclusive);
    try {
      final merged = <String, DownloadJob>{};
      if (await _file.exists()) {
        final persisted = jsonDecode(await _file.readAsString());
        if (persisted is Map &&
            persisted['version'] == 1 &&
            persisted['jobs'] is List) {
          for (final item in persisted['jobs'] as List) {
            if (item is! Map) continue;
            final job = DownloadJob.fromJson(Map<String, Object?>.from(item));
            if (!_dirtyIds.contains(job.id) && !_deletedIds.contains(job.id)) {
              merged[job.id] = job;
            }
          }
        }
      }
      for (final id in _dirtyIds) {
        final job = _jobs[id];
        if (job != null) merged[id] = job;
      }
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'version': 1,
          'jobs': [for (final job in merged.values) job.toJson()],
        }),
        flush: true,
      );
      await temp.rename(_file.path);
      _jobs
        ..clear()
        ..addAll(merged);
      _dirtyIds.clear();
      _deletedIds.clear();
    } finally {
      await lock.close();
    }
  }

  Future<DownloadJob> enqueue({
    required String id,
    required String episodeId,
    required Uri url,
    required String filePath,
  }) => _enqueue(() async {
    await _ensureLoaded();
    _validateMediaPath(filePath);
    final current = _jobs[id];
    if (current != null) return current;
    final job = DownloadJob(
      id: id,
      episodeId: episodeId,
      url: url,
      filePath: filePath,
    );
    _jobs[id] = job;
    _dirtyIds.add(id);
    await _write();
    _notify();
    return job;
  });

  Future<void> pause(String id) async {
    final active = _activeDownloads[id];
    if (active != null) {
      active.pauseRequested = true;
      // Give an already flushed response chunk a turn to reach the downloader
      // before aborting the socket. This preserves the partial .part file and
      // makes the next request carry the correct Range header.
      for (var attempt = 0; attempt < 10; attempt++) {
        if (active.finished.isCompleted || (_jobs[id]?.bytes ?? 0) > 0) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      active.request?.abort();
      await active.finished.future;
      return;
    }
    await _transition(id, DownloadState.paused);
  }

  Future<void> resume(String id) =>
      _transition(id, DownloadState.queued, clearError: true);
  Future<void> retry(String id) =>
      _transition(id, DownloadState.queued, clearError: true);

  Future<void> markProgress(
    String id, {
    required int bytes,
    required int total,
  }) => _enqueue(() async {
    await _ensureLoaded();
    final job = _require(id);
    if (bytes < 0 || total < 0 || (total > 0 && bytes > total)) {
      throw RangeError('下载进度无效');
    }
    _jobs[id] = job.copyWith(
      state: DownloadState.downloading,
      bytes: bytes,
      total: total,
      error: '',
    );
    _dirtyIds.add(id);
    await _write();
    _notify();
  });

  Future<void> complete(String id, {int? total}) => _transition(
    id,
    DownloadState.completed,
    bytes: total,
    total: total,
    clearError: true,
  );

  Future<void> download(String id) {
    final current = _activeDownloads[id];
    if (current != null) return current.finished.future;
    final active = _ActiveDownload();
    _activeDownloads[id] = active;
    return _enqueue(() async {
      try {
        await _download(id, active);
      } finally {
        if (identical(_activeDownloads[id], active)) {
          _activeDownloads.remove(id);
        }
        if (!active.finished.isCompleted) active.finished.complete();
      }
    });
  }

  Future<void> _download(String id, _ActiveDownload active) async {
    await _ensureLoaded();
    final job = _require(id);
    if (job.completed) return;
    final destination = File(job.filePath);
    if (await destination.exists()) {
      _jobs[id] = job.copyWith(
        state: DownloadState.failed,
        error: '下载目标已存在，请删除后重试',
      );
      _dirtyIds.add(id);
      await _write();
      _notify();
      return;
    }
    final part = File(job.filePath + '.part');
    final offset = await part.exists() ? await part.length() : 0;
    _jobs[id] = job.copyWith(
      state: DownloadState.downloading,
      bytes: offset,
      error: '',
    );
    _dirtyIds.add(id);
    await _write();
    final client = HttpClient();
    try {
      final request = await client.getUrl(job.url);
      active.request = request;
      if (active.pauseRequested) {
        request.abort();
        _jobs[id] = (_jobs[id] ?? job).copyWith(
          state: DownloadState.paused,
          error: '',
        );
        _dirtyIds.add(id);
        await _write();
        _notify();
        return;
      }
      if (offset > 0) {
        request.headers.set(
          HttpHeaders.rangeHeader,
          'bytes=' + offset.toString() + '-',
        );
      }
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw HttpException(
          'HTTP ' + response.statusCode.toString(),
          uri: job.url,
        );
      }
      final start = response.statusCode == HttpStatus.ok ? 0 : offset;
      if (response.statusCode == HttpStatus.partialContent && offset > 0) {
        final contentRange = response.headers.value(
          HttpHeaders.contentRangeHeader,
        );
        if (contentRange == null ||
            !contentRange.startsWith('bytes $offset-')) {
          throw const FormatException('服务器返回了不匹配的续传范围');
        }
      }
      final total = response.contentLength > 0
          ? start + response.contentLength
          : job.total;
      await part.parent.create(recursive: true);
      final sink = part.openWrite(
        mode: start > 0 ? FileMode.append : FileMode.write,
      );
      var bytes = start;
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          bytes += chunk.length;
          _jobs[id] = (_jobs[id] ?? job).copyWith(
            state: DownloadState.downloading,
            bytes: bytes,
            total: total,
          );
          _dirtyIds.add(id);
          _notify();
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (active.pauseRequested) {
        _jobs[id] = (_jobs[id] ?? job).copyWith(
          state: DownloadState.paused,
          bytes: bytes,
          total: total,
          error: '',
        );
        _dirtyIds.add(id);
        await _write();
        _notify();
        return;
      }
      if (total > 0 && bytes != total) {
        throw const FormatException('下载文件长度与服务器清单不一致');
      }
      await part.rename(job.filePath);
      _jobs[id] = (_jobs[id] ?? job).copyWith(
        state: DownloadState.completed,
        bytes: bytes,
        total: total,
        error: '',
      );
      _dirtyIds.add(id);
      await _write();
      _notify();
    } catch (error) {
      _jobs[id] = (_jobs[id] ?? job).copyWith(
        state: active.pauseRequested
            ? DownloadState.paused
            : DownloadState.failed,
        error: active.pauseRequested
            ? ''
            : error is FormatException
            ? error.message.toString()
            : error is HttpException
            ? 'HTTP 请求失败'
            : '下载失败（' + error.runtimeType.toString() + '）',
      );
      _dirtyIds.add(id);
      await _write();
      _notify();
    } finally {
      client.close(force: true);
    }
  }

  Future<void> fail(String id, String error) => _transition(
    id,
    DownloadState.failed,
    error: error.trim().isEmpty ? '下载失败' : error.trim(),
  );

  Future<void> remove(String id) async {
    if (_activeDownloads.containsKey(id)) await pause(id);
    await _enqueue(() async {
      await _ensureLoaded();
      final job = _jobs.remove(id);
      if (job == null) return;
      final file = File(job.filePath);
      final part = File(job.filePath + '.part');
      if (await file.exists()) await file.delete();
      if (await part.exists()) await part.delete();
      _deletedIds.add(id);
      await _write();
      _notify();
    });
  }

  DownloadJob _require(String id) => _jobs[id] ?? (throw StateError('下载任务不存在'));

  Future<void> _transition(
    String id,
    DownloadState state, {
    int? bytes,
    int? total,
    String? error,
    bool clearError = false,
  }) => _enqueue(() async {
    await _ensureLoaded();
    final job = _require(id);
    _jobs[id] = job.copyWith(
      state: state,
      bytes: bytes,
      total: total,
      error: clearError ? '' : error,
    );
    _dirtyIds.add(id);
    await _write();
    _notify();
  });

  void _validateMediaPath(String path) {
    if (path.isEmpty || path.split(RegExp(r'[\\/]')).contains('..')) {
      throw const FormatException('下载文件路径无效');
    }
    final root = _mediaDirectory.absolute.path;
    final target = File(path).absolute.path;
    final prefix = root.endsWith(Platform.pathSeparator)
        ? root
        : root + Platform.pathSeparator;
    final normalizedRoot = Platform.isWindows ? prefix.toLowerCase() : prefix;
    final normalizedTarget = Platform.isWindows ? target.toLowerCase() : target;
    if (!normalizedTarget.startsWith(normalizedRoot)) {
      throw const FormatException('下载文件必须保存在用户下载目录内');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final active in _activeDownloads.values) {
      active.pauseRequested = true;
      active.request?.abort();
    }
    super.dispose();
  }
}

class _ActiveDownload {
  final finished = Completer<void>();
  HttpClientRequest? request;
  bool pauseRequested = false;
}
