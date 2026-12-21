import 'dart:convert';

class UpdateManifest {
  const UpdateManifest({
    required this.version,
    required this.url,
    this.sha256 = '',
    this.notes = const [],
  });

  final String version;
  final Uri url;
  final String sha256;
  final List<String> notes;

  factory UpdateManifest.fromJson(String text) {
    final value = jsonDecode(text);
    if (value is! Map ||
        value['version'] is! String ||
        value['url'] is! String) {
      throw const FormatException('更新清单无效');
    }
    final url = Uri.tryParse(value['url'] as String);
    if (url == null || !url.isAbsolute || url.scheme != 'https') {
      throw const FormatException('更新地址必须使用 HTTPS');
    }
    final rawNotes = value['notes'];
    final sha256 = value['sha256'] is String ? value['sha256'] as String : '';
    if (sha256.isNotEmpty && !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256)) {
      throw const FormatException('更新文件摘要无效');
    }
    return UpdateManifest(
      version: value['version'] as String,
      url: url,
      sha256: sha256,
      notes: rawNotes is List
          ? [
              for (final item in rawNotes)
                if (item is String) item,
            ]
          : const [],
    );
  }
}

int? compareVersions(String left, String right) {
  List<int>? parse(String value) {
    final core = value
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first;
    final parts = core.split('.').map(int.tryParse).toList();
    return parts.any((part) => part == null) ? null : parts.cast<int>();
  }

  final a = parse(left), b = parse(right);
  if (a == null || b == null) return null;
  for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
