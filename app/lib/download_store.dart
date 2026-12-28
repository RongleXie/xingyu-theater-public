import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'catalog.dart' show Library;
import 'proxy_settings.dart';

enum DownloadState { queued, downloading, paused, failed, completed }

class DownloadPlaybackException implements Exception {
  const DownloadPlaybackException(this.message);

  final String message;

  @override
  String toString() => message;
}

@immutable
class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.episodeId,
    required this.url,
    required this.filePath,
    this.sourceId = '',
    this.title = '',
    this.episodeTitle = '',
    this.dramaId = '',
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
  final String sourceId;
  final String title;
  final String episodeTitle;
  final String dramaId;
  final DownloadState state;
  final int bytes;
  final int total;
  final String error;
  final int updatedAt;

  bool get completed => state == DownloadState.completed;
  bool get active =>
      state == DownloadState.queued || state == DownloadState.downloading;

  bool _sameTarget(DownloadJob other) =>
      id == other.id &&
      episodeId == other.episodeId &&
      filePath == other.filePath &&
      sourceId == other.sourceId &&
      dramaId == other.dramaId;

  bool _sameRecord(DownloadJob other) =>
      _sameTarget(other) &&
      updatedAt == other.updatedAt &&
      state == other.state &&
      url == other.url &&
      bytes == other.bytes &&
      total == other.total;

  DownloadJob copyWith({
    Uri? url,
    String? sourceId,
    String? title,
    String? episodeTitle,
    String? dramaId,
    DownloadState? state,
    int? bytes,
    int? total,
    String? error,
  }) => DownloadJob(
    id: id,
    episodeId: episodeId,
    url: url ?? this.url,
    filePath: filePath,
    sourceId: sourceId ?? this.sourceId,
    title: title ?? this.title,
    episodeTitle: episodeTitle ?? this.episodeTitle,
    dramaId: dramaId ?? this.dramaId,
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
    if (sourceId.isNotEmpty) 'sourceId': sourceId,
    if (title.isNotEmpty) 'title': title,
    if (episodeTitle.isNotEmpty) 'episodeTitle': episodeTitle,
    if (dramaId.isNotEmpty) 'dramaId': dramaId,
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
      sourceId: json['sourceId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      episodeTitle: json['episodeTitle'] as String? ?? '',
      dramaId: json['dramaId'] as String? ?? '',
      state: state,
      bytes: bytes,
      total: total,
      error: json['error'] as String? ?? '',
      updatedAt: json['updatedAt'] is int ? json['updatedAt'] as int : 0,
    );
  }
}

class DownloadStore extends ChangeNotifier {
  DownloadStore(
    this._file, {
    Directory? mediaDirectory,
    this.proxySettings = const ProxySettings(),
  }) : _mediaDirectory = mediaDirectory ?? _file.absolute.parent;

  final File _file;
  final Directory _mediaDirectory;
  final ProxySettings proxySettings;
  final _jobs = <String, DownloadJob>{};
  static final _heldJobs = <String>{};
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

  Future<Map<String, DownloadJob>> _readJobs() async {
    final jobs = <String, DownloadJob>{};
    if (!await _file.exists()) return jobs;
    final decoded = jsonDecode(await _file.readAsString());
    if (decoded is! Map ||
        decoded['version'] != 1 ||
        decoded['jobs'] is! List) {
      throw const FormatException('下载库版本无效');
    }
    for (final item in decoded['jobs'] as List) {
      if (item is Map) {
        final job = DownloadJob.fromJson(Map<String, Object?>.from(item));
        _validateMediaPath(job.filePath);
        jobs[job.id] = job;
      }
    }
    return jobs;
  }

  // A transfer owns its job until it has closed the partial file and saved
  // the final state. The JSON lock is held separately, only during a commit.
  // POSIX record locks alone do not exclude stores in the same process.
  Future<T> _withJobLock<T>(String id, Future<T> Function() action) async {
    final name = base64Url.encode(utf8.encode(id));
    final file = File('${_file.absolute.path}.job-$name.lock');
    final key = _normalize(file.path);
    if (!_heldJobs.add(key)) throw _DownloadBusy();
    try {
      await file.parent.create(recursive: true);
      final handle = await file.open(mode: FileMode.append);
      try {
        try {
          await handle.lock(FileLock.exclusive);
        } on FileSystemException catch (error) {
          final code = error.osError?.errorCode;
          if (Platform.isWindows
              ? code == 32 || code == 33
              : code == 11 || code == 13 || code == 35) {
            throw _DownloadBusy();
          }
          rethrow;
        }
        return await action();
      } finally {
        await handle.close();
      }
    } finally {
      _heldJobs.remove(key);
    }
  }

  // Never act on a stale row after acquiring the lock. Only a download may
  // follow a refreshed URL, and only for the same episode and destination.
  Future<T> _edit<T>(
    String id,
    Future<T> Function(DownloadJob? job) action, {
    bool resumeLatest = false,
  }) => _enqueue(() async {
    await _ensureLoaded();
    return _withJobLock(id, () async {
      final expected = _jobs[id];
      final saved = (await _readJobs())[id];
      final matches = expected == null || saved == null
          ? expected == saved
          : resumeLatest
          ? expected._sameTarget(saved)
          : expected._sameRecord(saved);
      if (!matches) {
        if (saved == null) {
          _jobs.remove(id);
        } else {
          _jobs[id] = saved;
        }
        _notify();
        throw StateError('下载任务已变更，请重新操作');
      }
      return action(saved);
    });
  });

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final saved = await _readJobs();
    _jobs
      ..clear()
      ..addAll(saved);
    for (final job in _jobs.values.toList()) {
      if (job.state != DownloadState.downloading) continue;
      try {
        await _withJobLock(job.id, () async {
          final latest = (await _readJobs())[job.id];
          if (latest == null) {
            _jobs.remove(job.id);
            return;
          }
          _jobs[job.id] = latest;
          if (latest.state != DownloadState.downloading) return;
          final part = File('${latest.filePath}.part');
          final bytes = await part.exists()
              ? await part.length()
              : latest.bytes;
          await _save(
            latest.copyWith(
              state: DownloadState.paused,
              bytes: bytes,
              error: '',
            ),
          );
        });
      } on _DownloadBusy {
        // Another window still owns this transfer. Only recover orphaned jobs.
      }
    }
    _loaded = true;
    _notify();
  }

  Future<void> load() => _enqueue(_ensureLoaded);

  // Read the atomically published file without waiting behind a transfer or
  // replacing its in-memory queue. A different window may have completed or
  // removed a job since this store first loaded.
  Future<List<DownloadJob>> completedSnapshot() async => [
    for (final job in (await _readJobs()).values)
      if (job.completed) job,
  ];

  Future<File> playableFile(String id, {DownloadJob? expected}) async {
    try {
      if (expected == null && !_loaded) await load();
      final job = expected ?? _jobs[id];
      final saved = (await _readJobs())[id];
      if (_disposed ||
          job == null ||
          !job.completed ||
          saved == null ||
          !saved._sameRecord(job)) {
        throw const DownloadPlaybackException('下载任务已变更或未完成，请重新打开下载列表');
      }
      final file = File(saved.filePath).absolute;
      await _validateLocalFile(file);
      if (!await file.exists() ||
          saved.bytes <= 0 ||
          (saved.total > 0 && saved.bytes != saved.total) ||
          await file.length() != saved.bytes) {
        throw const DownloadPlaybackException('下载文件缺失或不完整，请删除任务后重新下载');
      }
      return file;
    } on DownloadPlaybackException {
      rethrow;
    } catch (_) {
      throw const DownloadPlaybackException('无法读取下载文件，请检查文件或重新下载');
    }
  }

  Future<void> pauseAll() async {
    await Future.wait([for (final id in _activeDownloads.keys) pause(id)]);
  }

  Future<void> flush() => _tail;

  Future<void> _write(String id, DownloadJob? job) async {
    await Library.withLockedFile(_file, () async {
      final merged = await _readJobs();
      if (job == null) {
        merged.remove(id);
      } else {
        if (!merged.containsKey(id) &&
            merged.values.any(
              (other) => _normalize(other.filePath) == _normalize(job.filePath),
            )) {
          throw const FormatException('下载文件已被其他任务使用');
        }
        merged[id] = job;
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
    });
    _notify();
  }

  Future<DownloadJob> enqueue({
    required String id,
    required String episodeId,
    required Uri url,
    required String filePath,
    String sourceId = '',
    String title = '',
    String episodeTitle = '',
    String dramaId = '',
  }) => _edit(id, (current) async {
    _validateMediaPath(filePath);
    if ((url.scheme != 'http' && url.scheme != 'https') || url.host.isEmpty) {
      throw const FormatException('下载地址无效');
    }
    if (current != null &&
        (current.episodeId != episodeId ||
            _normalize(current.filePath) != _normalize(filePath) ||
            (sourceId.isNotEmpty &&
                current.sourceId.isNotEmpty &&
                current.sourceId != sourceId) ||
            (dramaId.isNotEmpty &&
                current.dramaId.isNotEmpty &&
                current.dramaId != dramaId))) {
      throw const FormatException('下载任务与所选剧集不匹配');
    }
    if (current != null && current.completed) {
      _jobs[id] = current;
      return current;
    }
    final changed = current != null && current.url != url;
    if (changed) {
      // A fresh URL need not identify the same file or quality. Discard the
      // old prefix before associating this path with the new representation.
      final part = File('$filePath.part');
      if (await part.exists()) {
        await _validateLocalFile(part);
        await part.delete();
      }
    }
    final previous =
        current ??
        DownloadJob(id: id, episodeId: episodeId, url: url, filePath: filePath);
    final job = previous.copyWith(
      url: url,
      sourceId: sourceId.isEmpty ? null : sourceId,
      title: title.isEmpty ? null : title,
      episodeTitle: episodeTitle.isEmpty ? null : episodeTitle,
      dramaId: dramaId.isEmpty ? null : dramaId,
      state: changed ? DownloadState.queued : null,
      bytes: changed ? 0 : null,
      total: changed ? 0 : null,
      error: changed ? '' : null,
    );
    await _save(job);
    return job;
  });

  Future<void> _save(DownloadJob job) => _write(job.id, job);

  Future<void> pause(String id) async {
    final active = _activeDownloads[id];
    if (active != null) {
      active.pause();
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
  }) => _edit(id, (job) async {
    if (job == null) throw StateError('下载任务不存在');
    if (bytes < 0 || total < 0 || (total > 0 && bytes > total)) {
      throw RangeError('下载进度无效');
    }
    await _save(
      job.copyWith(
        state: DownloadState.downloading,
        bytes: bytes,
        total: total,
        error: '',
      ),
    );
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
    return _edit<void>(id, (job) async {
      if (job == null) throw StateError('下载任务不存在');
      if (job.completed) {
        _jobs[id] = job;
        _notify();
        return;
      }
      await _download(job, active);
    }, resumeLatest: true).whenComplete(() {
      if (identical(_activeDownloads[id], active)) {
        _activeDownloads.remove(id);
      }
      if (!active.finished.isCompleted) active.finished.complete();
    });
  }

  Future<void> _download(DownloadJob job, _ActiveDownload active) async {
    final destination = File(job.filePath);
    final part = File('${job.filePath}.part');
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 10);
    active.client = client;
    try {
      applyProxy(client, proxySettings);
      await part.parent.create(recursive: true);
      await _validateLocalFile(part);
      if (await destination.exists()) {
        throw const FormatException('下载目标已存在，请删除后重试');
      }
      final offset = await part.exists() ? await part.length() : 0;
      job = job.copyWith(
        state: DownloadState.downloading,
        bytes: offset,
        total: offset == 0 ? 0 : job.total,
        error: '',
      );
      await _save(job);
      while (!active.pauseRequested) {
        final request = await client.getUrl(job.url);
        if (active.pauseRequested) {
          request.abort();
          break;
        }
        // A pause at the last byte still requires a verified response before
        // promotion. Request a fresh copy instead of an unsatisfiable range.
        final start = job.total > 0 && job.bytes >= job.total ? 0 : job.bytes;
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (start > 0) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
        }
        final response = await request.close();
        final range = _ResponseRange.parse(response, start, job.total);
        job = await _receive(job, active, part, response, range);
        // An unknown representation length cannot prove this was the final
        // segment. Keep its bytes and wait for an explicit resume.
        if (active.pauseRequested ||
            (response.statusCode == HttpStatus.partialContent &&
                range.total == 0)) {
          break;
        }
        if (job.bytes == job.total) {
          await part.rename(job.filePath);
          await _save(job.copyWith(state: DownloadState.completed));
          return;
        }
        await _save(job);
      }
      await _save(job.copyWith(state: DownloadState.paused));
    } catch (error) {
      await _save(
        job.copyWith(
          state: active.pauseRequested
              ? DownloadState.paused
              : DownloadState.failed,
          error: active.pauseRequested
              ? ''
              : error is FormatException
              ? error.message.toString()
              : error is HttpException
              ? 'HTTP 请求失败'
              : '下载失败（${error.runtimeType}）',
        ),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<DownloadJob> _receive(
    DownloadJob job,
    _ActiveDownload active,
    File part,
    HttpClientResponse response,
    _ResponseRange range,
  ) async {
    // A server ignoring Range must not destroy a good prefix if the replacement
    // fails. Append valid ranges in place and roll back invalid bodies.
    final replacing = range.start == 0 && job.bytes > 0;
    final file = replacing ? File('${part.path}.restart') : part;
    if (replacing) await _validateLocalFile(file);
    var bytes = range.start;
    final total = range.start > 0 && range.total == 0 ? job.total : range.total;
    try {
      final output = await file.open(
        mode: range.start == 0 ? FileMode.write : FileMode.append,
      );
      try {
        if (await output.length() != range.start) {
          throw const FormatException('下载文件已变更，请重试');
        }
        try {
          await for (final chunk in response) {
            if (active.pauseRequested) break;
            if (range.limit > 0 && chunk.length > range.limit - bytes) {
              throw const FormatException('下载数据超过服务器声明的范围');
            }
            await output.writeFrom(chunk);
            bytes += chunk.length;
            _jobs[job.id] = job.copyWith(bytes: bytes, total: total);
            _notify();
          }
          if (!active.pauseRequested &&
              (bytes == 0 || (range.limit > 0 && bytes != range.limit))) {
            throw const FormatException('下载文件长度与服务器清单不一致');
          }
        } catch (error) {
          if (!active.pauseRequested ||
              (error is! HttpException && error is! SocketException)) {
            await output.truncate(range.start);
            rethrow;
          }
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (replacing) {
        if (active.pauseRequested) return job;
        await file.rename(part.path);
      }
      final completeBody =
          response.statusCode == HttpStatus.ok && !active.pauseRequested;
      return job.copyWith(bytes: bytes, total: completeBody ? bytes : total);
    } finally {
      if (replacing && await file.exists()) await file.delete();
    }
  }

  Future<void> fail(String id, String error) => _transition(
    id,
    DownloadState.failed,
    error: error.trim().isEmpty ? '下载失败' : error.trim(),
  );

  Future<void> remove(String id) async {
    if (_activeDownloads.containsKey(id)) await pause(id);
    await _edit(id, (job) async {
      if (job == null) return;
      for (final suffix in ['', '.part', '.part.restart']) {
        final file = File('${job.filePath}$suffix');
        if (!await file.exists()) continue;
        try {
          await _validateLocalFile(file);
          await file.delete();
        } on FormatException {
          // Remove invalid records without touching linked files outside this profile.
          continue;
        }
      }
      await _write(id, null);
    });
  }

  Future<void> _transition(
    String id,
    DownloadState state, {
    int? bytes,
    int? total,
    String? error,
    bool clearError = false,
  }) => _edit(id, (job) async {
    if (job == null) throw StateError('下载任务不存在');
    await _save(
      job.copyWith(
        state: state,
        bytes: bytes,
        total: total,
        error: clearError ? '' : error,
      ),
    );
  });

  String _normalize(String path) =>
      Platform.isWindows ? path.replaceAll('/', '\\').toLowerCase() : path;

  Future<void> _validateLocalFile(File file) async {
    _validateMediaPath(file.path);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if ((type != FileSystemEntityType.file &&
            type != FileSystemEntityType.notFound) ||
        await FileSystemEntity.type(_mediaDirectory.path, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw const FormatException('下载目录或文件类型无效');
    }
    final root = await _mediaDirectory.resolveSymbolicLinks();
    final parent = await file.parent.resolveSymbolicLinks();
    if (_normalize(parent) != _normalize(root)) {
      _validateMediaPath(parent, resolvedRoot: root);
    }
  }

  void _validateMediaPath(String path, {String? resolvedRoot}) {
    if (path.isEmpty || path.split(RegExp(r'[\\/]')).contains('..')) {
      throw const FormatException('下载文件路径无效');
    }
    final root = _normalize(resolvedRoot ?? _mediaDirectory.absolute.path);
    final target = _normalize(File(path).absolute.path);
    final prefix = root.endsWith(Platform.pathSeparator)
        ? root
        : root + Platform.pathSeparator;
    if (!target.startsWith(prefix)) {
      throw const FormatException('下载文件必须保存在用户下载目录内');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final active in _activeDownloads.values) {
      active.pause();
    }
    super.dispose();
  }
}

class _DownloadBusy extends StateError {
  _DownloadBusy() : super('其他窗口正在操作该下载任务');
}

class _ActiveDownload {
  final finished = Completer<void>();
  HttpClient? client;
  bool pauseRequested = false;

  void pause() {
    pauseRequested = true;
    client?.close(force: true);
  }
}

class _ResponseRange {
  const _ResponseRange(this.start, this.limit, this.total);

  final int start;
  final int limit; // Exclusive end of this response, or 0 for chunked HTTP 200.
  final int total; // Size of the whole representation, or 0 when unknown.

  static final _pattern = RegExp(
    r'^bytes (\d+)-(\d+)/(\d+|\*)$',
    caseSensitive: false,
  );

  factory _ResponseRange.parse(
    HttpClientResponse response,
    int offset,
    int previousTotal,
  ) {
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    if (encoding != null && encoding.toLowerCase() != 'identity') {
      throw const FormatException('服务器返回了不支持的下载编码');
    }
    final length = response.contentLength;
    final header = response.headers.value(HttpHeaders.contentRangeHeader);
    if (response.statusCode == HttpStatus.ok) {
      if (header != null || length == 0) {
        throw const FormatException('服务器未返回完整文件');
      }
      final size = length > 0 ? length : 0;
      return _ResponseRange(0, size, size);
    }
    if (response.statusCode != HttpStatus.partialContent) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final match = _pattern.firstMatch(header ?? '');
    final start = int.tryParse(match?[1] ?? '');
    final end = int.tryParse(match?[2] ?? '');
    final total = match?[3] == '*' ? 0 : int.tryParse(match?[3] ?? '');
    if (start != offset ||
        end == null ||
        end < offset ||
        end + 1 <= 0 ||
        total == null ||
        (total == 0 && match?[3] != '*') ||
        (total > 0 && end >= total) ||
        (offset > 0 &&
            previousTotal > 0 &&
            (end >= previousTotal || (total > 0 && total != previousTotal))) ||
        (length >= 0 && length != end + 1 - offset)) {
      throw const FormatException('服务器返回了不匹配的续传范围');
    }
    return _ResponseRange(offset, end + 1, total);
  }
}
