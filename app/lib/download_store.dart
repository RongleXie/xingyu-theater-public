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
    if (url == null || !url.hasScheme) throw const FormatException('下载地址无效');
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
  DownloadStore(this._file);

  final File _file;
  final _jobs = <String, DownloadJob>{};
  Future<void> _tail = Future<void>.value();
  bool _loaded = false;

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
    _loaded = true;
    if (!await _file.exists()) return;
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
        _jobs[job.id] = job;
      }
    }
    notifyListeners();
  }

  Future<void> load() => _enqueue(_ensureLoaded);

  Future<void> _write() async {
    await _file.parent.create(recursive: true);
    final lock = await File(_file.path + '.lock').open(mode: FileMode.append);
    await lock.lock(FileLock.exclusive);
    try {
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'version': 1,
          'jobs': [for (final job in _jobs.values) job.toJson()],
        }),
        flush: true,
      );
      await temp.rename(_file.path);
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
    final current = _jobs[id];
    if (current != null) return current;
    final job = DownloadJob(
      id: id,
      episodeId: episodeId,
      url: url,
      filePath: filePath,
    );
    _jobs[id] = job;
    await _write();
    notifyListeners();
    return job;
  });

  Future<void> pause(String id) => _transition(id, DownloadState.paused);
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
    await _write();
    notifyListeners();
  });

  Future<void> complete(String id, {int? total}) => _transition(
    id,
    DownloadState.completed,
    bytes: total,
    total: total,
    clearError: true,
  );

  Future<void> download(String id) => _enqueue(() async {
    await _ensureLoaded();
    final job = _require(id);
    if (job.completed) return;
    final part = File(job.filePath + '.part');
    final offset = await part.exists() ? await part.length() : 0;
    _jobs[id] = job.copyWith(
      state: DownloadState.downloading,
      bytes: offset,
      error: '',
    );
    await _write();
    final client = HttpClient();
    try {
      final request = await client.getUrl(job.url);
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
          _jobs[id] = _jobs[id]!.copyWith(
            state: DownloadState.downloading,
            bytes: bytes,
            total: total,
          );
          notifyListeners();
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      await part.rename(job.filePath);
      _jobs[id] = _jobs[id]!.copyWith(
        state: DownloadState.completed,
        bytes: bytes,
        total: total,
        error: '',
      );
      await _write();
      notifyListeners();
    } catch (error) {
      _jobs[id] = _jobs[id]!.copyWith(
        state: DownloadState.failed,
        error: error.toString(),
      );
      await _write();
      notifyListeners();
    } finally {
      client.close(force: true);
    }
  });

  Future<void> fail(String id, String error) => _transition(
    id,
    DownloadState.failed,
    error: error.trim().isEmpty ? '下载失败' : error.trim(),
  );

  Future<void> remove(String id) => _enqueue(() async {
    await _ensureLoaded();
    final job = _jobs.remove(id);
    if (job == null) return;
    final file = File(job.filePath);
    if (await file.exists()) await file.delete();
    await _write();
    notifyListeners();
  });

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
    await _write();
    notifyListeners();
  });
}
