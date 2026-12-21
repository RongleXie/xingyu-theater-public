import 'dart:io';

enum ProxyMode { direct, system, manual }

class ProxySettings {
  const ProxySettings({
    this.mode = ProxyMode.system,
    this.host = '',
    this.port = 0,
    this.username = '',
    this.password = '',
  });

  final ProxyMode mode;
  final String host;
  final int port;
  final String username;
  final String password;

  bool get valid =>
      mode != ProxyMode.manual ||
      (host.trim().isNotEmpty && port >= 1 && port <= 65535);

  String get proxyUri {
    if (mode != ProxyMode.manual || !valid) return '';
    final credentials = username.isEmpty
        ? ''
        : Uri.encodeComponent(username) +
              ':' +
              Uri.encodeComponent(password) +
              '@';
    return 'http://' + credentials + host + ':' + port.toString();
  }

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'host': host,
    'port': port,
    'username': username,
    'password': password,
  };

  factory ProxySettings.fromJson(Object? value) {
    if (value is! Map) return const ProxySettings();
    final mode = ProxyMode.values.firstWhere(
      (item) => item.name == value['mode'],
      orElse: () => ProxyMode.system,
    );
    return ProxySettings(
      mode: mode,
      host: value['host'] is String ? value['host'] as String : '',
      port: value['port'] is int ? value['port'] as int : 0,
      username: value['username'] is String ? value['username'] as String : '',
      password: value['password'] is String ? value['password'] as String : '',
    );
  }
}

void applyProxy(HttpClient client, ProxySettings settings) {
  if (settings.mode == ProxyMode.manual && settings.valid) {
    client.findProxy = (_) =>
        'PROXY ' + settings.host + ':' + settings.port.toString();
  } else if (settings.mode == ProxyMode.direct) {
    client.findProxy = (_) => 'DIRECT';
  }
}
