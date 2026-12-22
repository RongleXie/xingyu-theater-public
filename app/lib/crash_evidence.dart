import 'dart:convert';
import 'dart:io';

import 'diagnostics.dart';

class CrashEvidence {
  const CrashEvidence({
    required this.time,
    required this.error,
    required this.stack,
    this.source = 'flutter',
  });

  final DateTime time;
  final String error;
  final String stack;
  final String source;

  Map<String, Object?> toJson() => {
    'time': time.toIso8601String(),
    'error': redactDiagnostics(error),
    'stack': redactDiagnostics(stack),
    'source': source,
  };
}

class CrashEvidenceStore {
  CrashEvidenceStore(this._file);
  final File _file;
  static final _queues = <String, Future<void>>{};

  String get _path => _file.absolute.path;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final previous = _queues[_path] ?? Future<void>.value();
    final result = previous.then((_) => _withFileLock(action));
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _queues[_path] = tail;
    return result.whenComplete(() {
      if (identical(_queues[_path], tail)) _queues.remove(_path);
    });
  }

  Future<T> _withFileLock<T>(Future<T> Function() action) async {
    await _file.parent.create(recursive: true);
    final lock = await File('$_path.lock').open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      return await action();
    } finally {
      await lock.close();
    }
  }

  Future<void> record(
    Object error,
    StackTrace stack, {
    String source = 'flutter',
  }) => _enqueue(() => _record(error, stack, source: source));

  Future<void> _record(
    Object error,
    StackTrace stack, {
    required String source,
  }) async {
    final rows = <Object?>[];
    if (await _file.exists()) {
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is List) rows.addAll(decoded.take(49));
    }
    rows.insert(
      0,
      CrashEvidence(
        time: DateTime.now().toUtc(),
        error: error.toString(),
        stack: stack.toString(),
        source: source,
      ).toJson(),
    );
    final temp = File('${_file.path}.tmp');
    await temp.writeAsString(jsonEncode(rows), flush: true);
    await temp.rename(_file.path);
  }

  Future<List<CrashEvidence>> read() => _enqueue(_read);

  Future<List<CrashEvidence>> _read() async {
    if (!await _file.exists()) return const [];
    final decoded = jsonDecode(await _file.readAsString());
    if (decoded is! List) throw const FormatException('崩溃证据格式无效');
    return [
      for (final item in decoded)
        if (item is Map && item['time'] is String)
          CrashEvidence(
            time: DateTime.tryParse(item['time'] as String) ?? DateTime(2000),
            error: item['error'] as String? ?? '',
            stack: item['stack'] as String? ?? '',
            source: item['source'] as String? ?? '',
          ),
    ];
  }
}
