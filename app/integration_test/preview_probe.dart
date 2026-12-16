import 'package:xingyu/hongguo.dart';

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

bool previewUnavailable(Object? lookupError, {String? playbackError}) {
  if (lookupError != null) {
    if (hongguoUnavailable(lookupError)) return true;
    throw StateError('Preview lookup failed: ${lookupError.runtimeType}');
  }
  if (playbackError != null) {
    throw StateError('Preview playback failed: $playbackError');
  }
  return false;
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
