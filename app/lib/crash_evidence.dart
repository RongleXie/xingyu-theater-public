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

  Future<void> record(
    Object error,
    StackTrace stack, {
    String source = 'flutter',
  }) async {
    await _file.parent.create(recursive: true);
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

  Future<List<CrashEvidence>> read() async {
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
