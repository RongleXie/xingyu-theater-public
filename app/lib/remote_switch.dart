import 'dart:convert';
import 'dart:io';

import 'proxy_settings.dart';

class RemoteSwitchVerdict {
  const RemoteSwitchVerdict({
    required this.enabled,
    this.message = '',
    this.revision = 0,
  });

  final bool enabled;
  final String message;
  final int revision;
}

RemoteSwitchVerdict? parseRemoteSwitch(String text) {
  final value = jsonDecode(text);
  if (value is! Map || value['enabled'] is! bool) return null;
  return RemoteSwitchVerdict(
    enabled: value['enabled'] as bool,
    message: value['message'] is String ? value['message'] as String : '',
    revision: value['revision'] is int ? value['revision'] as int : 0,
  );
}

RemoteSwitchVerdict? mergeRemoteSwitch(Iterable<RemoteSwitchVerdict> verdicts) {
  final items = verdicts.toList();
  if (items.isEmpty) return null;
  items.sort((a, b) => b.revision.compareTo(a.revision));
  for (final item in items) {
    if (item.enabled) return item;
  }
  return items.first;
}

class RemoteSwitchClient {
  const RemoteSwitchClient({this.proxySettings = const ProxySettings()});

  final ProxySettings proxySettings;

  Future<RemoteSwitchVerdict> fetch(Uri uri) async {
    if (uri.scheme != 'https') {
      throw const FormatException('远程地址必须使用 HTTPS');
    }
    final client = HttpClient();
    applyProxy(client, proxySettings);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      final verdict = parseRemoteSwitch(body);
      if (verdict == null) throw const FormatException('远程开关格式无效');
      return verdict;
    } finally {
      client.close(force: true);
    }
  }
}
