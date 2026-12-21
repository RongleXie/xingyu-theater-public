import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/app_capabilities.dart';
import 'package:xingyu/system_media_session.dart';

void main() {
  test('background audio is advertised only on supported platforms', () {
    final previous = debugDefaultTargetPlatformOverride;
    addTearDown(() => debugDefaultTargetPlatformOverride = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(supportsCapability(AppCapability.backgroundAudio), isTrue);
    expect(createPlaybackMediaSession(), isA<FlutterPlaybackMediaSession>());

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(supportsCapability(AppCapability.backgroundAudio), isTrue);
    expect(createPlaybackMediaSession(), isA<FlutterPlaybackMediaSession>());

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(supportsCapability(AppCapability.backgroundAudio), isFalse);
    expect(
      createPlaybackMediaSession(),
      isA<UnsupportedPlaybackMediaSession>(),
    );
  });
}
