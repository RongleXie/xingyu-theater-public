import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:xingyu/playback.dart';

class TestDecoder extends ValueNotifier<VideoPlayerValue>
    implements PlaybackBackend {
  TestDecoder()
    : super(const VideoPlayerValue(duration: Duration(seconds: 30)));

  @override
  Widget get surface => const Text('test video');

  @override
  Future<void> initialize() async {
    value = value.copyWith(isInitialized: true);
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);

  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position, isCompleted: false);
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    super.dispose();
  }
}
