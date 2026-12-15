import 'package:flutter_test/flutter_test.dart';

import '../integration_test/preview_probe.dart';

void main() {
  const success = PreviewCheckpoint('hg-123-1', 2);

  test('missing preview and lookup timeout allow the next candidate', () async {
    const errors = ['首集试看暂不可用，请重试或返回详情前往红果官网', '获取播放地址超时，请检查网络后重试', null];
    final result = await verifyPreviews((i) async {
      if (previewUnavailable(errors[i])) return null;
      return success;
    });
    expect(result, same(success));
  });

  test('native failure cannot be hidden by a later success', () async {
    final tried = <int>[];
    final result = verifyPreviews((i) async {
      tried.add(i);
      if (i == 0 && previewUnavailable('片源无法播放，请重试或更换剧集')) return null;
      return success;
    });
    await expectLater(result, throwsStateError);
    expect(tried, [0]);
    expect(() => previewUnavailable('unknown error'), throwsStateError);
  });

  test('five unavailable previews fail the run', () async {
    final tried = <int>[];
    final result = verifyPreviews((i) async {
      tried.add(i);
      return null;
    });
    await expectLater(result, throwsStateError);
    expect(tried, [0, 1, 2, 3, 4]);
  });

  test('only the paused episode at its exact position counts', () {
    expect(() => success.verify({'hg-456-1': 2}), throwsStateError);
    expect(() => success.verify({'hg-123-1': 1}), throwsStateError);
    success.verify({'hg-123-1': 2});
  });
}
