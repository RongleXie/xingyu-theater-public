import 'dart:convert';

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
    return uri == null ? '[地址]' : uri.scheme + '://' + uri.host + '/[已隐藏]';
  });
  output = output.replaceAllMapped(
    _field,
    (match) => _secretKey.hasMatch(match.group(1)!)
        ? match.group(1)! + '[已隐藏]'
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
