import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/hongguo.dart';

import '../integration_test/preview_probe.dart';

void main() {
  const success = PreviewCheckpoint('hg-123-1', 2);

  test('missing preview and lookup timeout allow the next candidate', () async {
    final errors = [
      const HongguoNoPreview(),
      TimeoutException('late'),
      const HongguoHttpError(503),
      const HongguoNoEpisodes(title: 'Empty', summary: ''),
      const HongguoStructureError('暂时没有结构化数据', unavailable: true),
      null,
    ];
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
      if (i == 0 && previewUnavailable(null, playbackError: '片源无法播放')) {
        return null;
      }
      return success;
    });
    await expectLater(result, throwsStateError);
    expect(tried, [0]);
    expect(
      () => previewUnavailable(null, playbackError: '获取播放地址超时，请检查网络后重试'),
      throwsStateError,
    );
  });

  for (final error in [
    const HongguoStructureError('unexpected series'),
    const HongguoStructureError('红果首集与当前剧目不匹配'),
    const FormatException('invalid JSON'),
    StateError('unexpected state'),
    const HongguoHttpError(302),
    const HongguoHttpError(400),
    const HttpException('invalid response'),
  ]) {
    test('a later success cannot hide $error', () async {
      final tried = <int>[];
      final result = verifyPreviews((i) async {
        tried.add(i);
        if (i == 0 && previewUnavailable(error)) return null;
        return success;
      });
      await expectLater(result, throwsStateError);
      expect(tried, [0]);
    });
  }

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
