import 'dart:convert';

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

RemoteSwitchVerdict? mergeRemoteSwitch(
  Iterable<RemoteSwitchVerdict> verdicts,
) {
  final items = verdicts.toList();
  if (items.isEmpty) return null;
  items.sort((a, b) => b.revision.compareTo(a.revision));
  for (final item in items) {
    if (item.enabled) return item;
  }
  return items.first;
}
