// A null result is reserved for an unavailable upstream candidate. Never
// catch a decoder, navigation or assertion failure to try another title.
Future<PreviewCheckpoint> verifyPreviews(
  Future<PreviewCheckpoint?> Function(int index) probe,
) async {
  for (var i = 0; i < 5; i++) {
    final result = await probe(i);
    if (result != null) return result;
  }
  throw StateError('No Hongguo preview advanced and paused');
}

bool previewUnavailable(String? error) {
  if (error == null) return false;
  if (error == '首集试看暂不可用，请重试或返回详情前往红果官网' || error == '获取播放地址超时，请检查网络后重试') {
    return true;
  }
  throw StateError('Preview playback failed: $error');
}

class PreviewCheckpoint {
  const PreviewCheckpoint(this.episode, this.seconds);

  final String episode;
  final int seconds;

  void verify(Map<String, int> progress) {
    if (seconds <= 0 || progress[episode] != seconds) {
      throw StateError(
        '$episode paused at $seconds s, saved ${progress[episode]} s',
      );
    }
  }
}
