import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/playback_features.dart';

void main() {
  test('skip range computes intro and outro targets', () {
    const range = SkipRange(introSeconds: 8, outroSeconds: 12);
    expect(range.targetIntro(3), 8);
    expect(range.targetIntro(9), isNull);
    expect(range.targetOutro(100, 88), 100);
  });

  test('watch statistics aggregate unique episodes', () {
    final stats = calculateWatchStatistics([
      (seconds: 60, episodeId: 'a'),
      (seconds: 120, episodeId: 'a'),
      (seconds: 30, episodeId: 'b'),
    ]);
    expect(stats.totalSeconds, 210);
    expect(stats.episodes, 2);
  });
}
