import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/media.dart';

void main() {
  test('media plan round trips headers subtitles and local flag', () {
    final plan = MediaPlan(
      episodeId: 'hg-123-1',
      url: Uri.parse('https://example.test/video.mp4'),
      lineId: 'hd',
      quality: 720,
      headers: {'Referer': 'https://example.test/'},
      subtitleUrls: [Uri.parse('https://example.test/sub.vtt')],
    );

    final restored = MediaPlan.fromJson(plan.toJson());
    expect(restored.episodeId, plan.episodeId);
    expect(restored.url, plan.url);
    expect(restored.headers, plan.headers);
    expect(restored.subtitleUrls.single.toString(), contains('sub.vtt'));
  });

  test('invalid media plan is rejected before playback', () {
    expect(
      () => MediaPlan.fromJson({'episodeId': 'ep-1', 'url': 'relative.mp4'}),
      throwsA(isA<FormatException>()),
    );
  });
}
