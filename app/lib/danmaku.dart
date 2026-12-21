class DanmakuCue {
  const DanmakuCue({
    required this.timeMs,
    required this.text,
    this.color = 0xffffffff,
  });

  final int timeMs;
  final String text;
  final int color;
}

List<DanmakuCue> parseDanmakuJson(Object? value) {
  if (value is! List) return const [];
  final cues = <DanmakuCue>[];
  for (final item in value) {
    if (item is! Map || item['timeMs'] is! int || item['text'] is! String) {
      continue;
    }
    final text = (item['text'] as String).trim();
    if (text.isEmpty) continue;
    cues.add(
      DanmakuCue(
        timeMs: (item['timeMs'] as int).clamp(0, 86400000),
        text: text,
        color: item['color'] is int ? item['color'] as int : 0xffffffff,
      ),
    );
  }
  cues.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return List.unmodifiable(cues);
}

List<DanmakuCue> cuesAt(List<DanmakuCue> cues, int positionMs) => [
  for (final cue in cues)
    if ((cue.timeMs - positionMs).abs() <= 8000) cue,
];
