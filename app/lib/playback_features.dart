import 'dart:math' as math;

class SkipRange {
  const SkipRange({this.introSeconds = 0, this.outroSeconds = 0});

  final int introSeconds;
  final int outroSeconds;

  int? targetIntro(int position) =>
      introSeconds > position ? introSeconds : null;

  int? targetOutro(int duration, int position) {
    final target = duration - outroSeconds;
    return outroSeconds > 0 && position >= target && target > 0
        ? duration
        : null;
  }
}

class WatchStatistics {
  const WatchStatistics({required this.totalSeconds, required this.episodes});

  final int totalSeconds;
  final int episodes;

  String get totalLabel {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    return hours > 0 ? '$hours小时$minutes分钟' : '$minutes分钟';
  }
}

WatchStatistics calculateWatchStatistics(
  Iterable<({int seconds, String episodeId})> events,
) {
  var total = 0;
  final episodes = <String>{};
  for (final event in events) {
    total += math.max(0, event.seconds);
    if (event.episodeId.isNotEmpty) episodes.add(event.episodeId);
  }
  return WatchStatistics(totalSeconds: total, episodes: episodes.length);
}
