import 'dart:convert';

// Playback diagnostics use only closed vocabularies. Even a redacted URL
// would expose a host, and decoder messages can contain paths and headers.
enum PlaybackOrigin {
  asset('内置样片'),
  download('下载文件'),
  hongguo('红果首集'),
  blender('Blender'),
  online('在线片源');

  const PlaybackOrigin(this.label);
  final String label;
}

enum PlaybackStage {
  release('释放播放器'),
  resolve('解析地址'),
  relay('代理启动'),
  read('代理读流'),
  file('打开文件'),
  open('打开片源'),
  initialize('初始化'),
  restore('恢复位置'),
  progress('读取进度'),
  play('开始播放'),
  pause('暂停'),
  seek('跳转位置'),
  stall('播放停滞'),
  callback('播放器回调');

  const PlaybackStage(this.label);
  final String label;
}

enum PlaybackFailureKind {
  timeout('超时'),
  connection('连接异常'),
  response('响应异常'),
  noPreview('无公开试看'),
  invalid('数据无效'),
  missing('缺失或损坏'),
  file('文件访问异常'),
  unknown('原因未知');

  const PlaybackFailureKind(this.label);
  final String label;
}

String playbackFailureSummary({
  required PlaybackOrigin origin,
  required PlaybackStage stage,
  required PlaybackFailureKind kind,
  required Duration elapsed,
  required bool resumed,
  required bool clockAdvanced,
}) =>
    '${origin.label} · ${stage.label} · ${kind.label} · '
    '${elapsed.inMilliseconds} 毫秒 · ${resumed ? '续播' : '从头'} · '
    '${clockAdvanced ? '时钟已前进' : '时钟未前进'}';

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
    return uri == null ? '[地址]' : '${uri.scheme}://${uri.host}/[已隐藏]';
  });
  output = output.replaceAllMapped(
    _field,
    (match) => _secretKey.hasMatch(match.group(1)!)
        ? '${match.group(1)!}[已隐藏]'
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
