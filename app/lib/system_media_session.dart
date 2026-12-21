import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_media_session/flutter_media_session.dart';

enum PlaybackCommand {
  play,
  pause,
  stop,
  seekBack,
  seekForward,
  seekTo,
  previous,
  next,
}

typedef PlaybackCommandHandler = Future<void> Function(
  PlaybackCommand command, {
  Duration? position,
});

class SystemMediaSnapshot {
  const SystemMediaSnapshot({
    required this.title,
    required this.album,
    required this.position,
    required this.duration,
    required this.speed,
    required this.playing,
  });

  final String title;
  final String album;
  final Duration position;
  final Duration duration;
  final double speed;
  final bool playing;
}

abstract interface class PlaybackMediaSession {
  bool get supportsBackgroundAudio;

  Future<void> activate(PlaybackCommandHandler onCommand);

  Future<void> update(SystemMediaSnapshot snapshot);

  Future<void> deactivate();
}

PlaybackMediaSession createPlaybackMediaSession() =>
    switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.windows => FlutterPlaybackMediaSession(),
      _ => const UnsupportedPlaybackMediaSession(),
    };

class UnsupportedPlaybackMediaSession implements PlaybackMediaSession {
  const UnsupportedPlaybackMediaSession();

  @override
  bool get supportsBackgroundAudio => false;

  @override
  Future<void> activate(PlaybackCommandHandler onCommand) async {}

  @override
  Future<void> update(SystemMediaSnapshot snapshot) async {}

  @override
  Future<void> deactivate() async {}
}

class FlutterPlaybackMediaSession implements PlaybackMediaSession {
  FlutterPlaybackMediaSession({FlutterMediaSession? session})
    : _session = session ?? FlutterMediaSession();

  final FlutterMediaSession _session;
  bool _active = false;

  @override
  bool get supportsBackgroundAudio => true;

  @override
  Future<void> activate(PlaybackCommandHandler onCommand) async {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await _session.setAppId('studio.xingyu.xingyu');
    }
    // video_player_android owns audio focus when mixWithOthers is false. Keep
    // interruption handling in one place and mirror native state changes below.
    _session.setActionHandler(
      onPlay: () => unawaited(onCommand(PlaybackCommand.play)),
      onPause: () => unawaited(onCommand(PlaybackCommand.pause)),
      onStop: () => unawaited(onCommand(PlaybackCommand.stop)),
      onSkipToPrevious: () => unawaited(onCommand(PlaybackCommand.previous)),
      onSkipToNext: () => unawaited(onCommand(PlaybackCommand.next)),
      onRewind: () => unawaited(onCommand(PlaybackCommand.seekBack)),
      onFastForward: () => unawaited(onCommand(PlaybackCommand.seekForward)),
      onSeekTo: (position) =>
          unawaited(onCommand(PlaybackCommand.seekTo, position: position)),
    );
    await _session.activate();
    _active = true;
  }

  @override
  Future<void> update(SystemMediaSnapshot snapshot) async {
    if (!_active) return;
    await FlutterMediaSessionPlatform.instance.updateMetadata(
      MediaMetadata(
        title: snapshot.title,
        artist: '星屿剧场',
        album: snapshot.album,
        duration: snapshot.duration,
      ),
    );
    await FlutterMediaSessionPlatform.instance.updatePlaybackState(
      PlaybackState(
        status: snapshot.playing
            ? PlaybackStatus.playing
            : PlaybackStatus.paused,
        position: snapshot.position,
        speed: snapshot.speed,
      ),
    );
  }

  @override
  Future<void> deactivate() async {
    if (!_active) return;
    _active = false;
    await _session.deactivate();
  }
}
