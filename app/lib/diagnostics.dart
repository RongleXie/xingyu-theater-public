import 'dart:convert';

final _secretKey = RegExp(
  r'(token|cookie|password|passwd|secret|credential|authorization|api[_-]?key|sign|signature|账号|密码|令牌|密钥)',
  caseSensitive: false,
);
final _url = RegExp(r'https?://[^\s]+');

String redactDiagnostics(String input) {
  var output = input.replaceAllMapped(_url, (match) {
    final value = match.group(0)!;
    final uri = Uri.tryParse(value);
    return uri == null ? '[地址]' : uri.scheme + '://' + uri.host + '/[已隐藏]';
  });
  output = output.replaceAllMapped(
    RegExp(r'([A-Za-z0-9_-]+\s*[=:：]\s*)([^\s,;，；]+)'),
    (match) => _secretKey.hasMatch(match.group(1)!)
        ? match.group(1)! + '[已隐藏]'
        : match.group(0)!,
  );
  return output;
}

String diagnosticsJson(Map<String, Object?> value) => jsonEncode(
  value.map((key, value) => MapEntry(key, redactDiagnostics('$value'))),
);
