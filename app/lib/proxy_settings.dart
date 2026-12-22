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

  bool get valid {
    if (mode != ProxyMode.manual) return true;
    return host.isNotEmpty &&
        host == host.trim() &&
        RegExp(
          r'^(?:[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?|\[[0-9A-Fa-f:.]+\])$',
        ).hasMatch(host) &&
        port >= 1 &&
        port <= 65535 &&
        !(username.isEmpty && password.isNotEmpty);
  }

  bool get isDefault =>
      mode == ProxyMode.system &&
      host.isEmpty &&
      port == 0 &&
      username.isEmpty &&
      password.isEmpty;

  String get endpoint =>
      mode == ProxyMode.manual && valid ? 'http://$host:$port' : '';

  String get proxyUri {
    if (mode != ProxyMode.manual || !valid) return '';
    final credentials = username.isEmpty
        ? ''
        : '${Uri.encodeComponent(username)}:${Uri.encodeComponent(password)}@';
    return 'http://$credentials$host:$port';
  }

  Map<String, Object?> toJson({bool includeCredentials = true}) => {
    'mode': mode.name,
    'host': host,
    'port': port,
    if (includeCredentials) 'username': username,
    if (includeCredentials) 'password': password,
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
  if (settings.mode == ProxyMode.manual) {
    if (!settings.valid) {
      client.findProxy = (_) => throw const FormatException('代理配置无效');
      return;
    }
    client.findProxy = (_) => 'PROXY ${settings.host}:${settings.port}';
    if (settings.username.isNotEmpty) {
      final expectedHost = settings.host.replaceAll(RegExp(r'^\[|\]$'), '');
      client.authenticateProxy = (host, port, scheme, realm) async {
        if (host != expectedHost ||
            port != settings.port ||
            scheme.toLowerCase() != 'basic') {
          return false;
        }
        client.addProxyCredentials(
          host,
          port,
          realm ?? '',
          HttpClientBasicCredentials(settings.username, settings.password),
        );
        return true;
      };
    }
  } else if (settings.mode == ProxyMode.direct) {
    client.findProxy = (_) => 'DIRECT';
  } else {
    client.findProxy = HttpClient.findProxyFromEnvironment;
  }
}
