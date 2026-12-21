# P1 technical design

## Source adapter

Define a small `SourceAdapter` contract with source ID, capabilities, list, detail, and resolve methods. Adapters return the shared P0 content model and never write raw network payloads into UI state. The first additional source must use public fixture data and an explicit license boundary.

## Playback expansion

A detail can expose multiple `PlayLine` values and seasons. The playback session selects a line and season by stable IDs, keeps the previous playable session while a new line loads, and emits a recoverable error when all lines fail. Preloading uses the same media plan as active playback and is cancelled on generation changes.

## Device surfaces

Keep one domain model and add form-factor-specific shells for phone, pad, window, and television. Focus behavior is explicit for TV. System media commands and background audio are routed through a small platform service with no-op behavior where the platform lacks support.

## Platform media session

Use the pinned `flutter_media_session` 3.3.1 adapter for Android and Windows. `Playback` remains the single owner of episode identity, progress, decoder state, and command handling. The adapter publishes episode metadata and playback state, and forwards OS play, pause, stop, seek, previous, and next actions into that same `Playback` instance. Keep the existing `VideoPlayerOptions.allowBackgroundPlayback` setting. `video_player_android` owns Android audio focus, so keep the media session's automatic interruption handler disabled and mirror native playing-state changes back to the OS session. On Android, first activation may request notification permission when the system requires it. An already-started session keeps playing when the app is hidden. A load that finishes after backgrounding must not start automatically. Unsupported targets use a no-op adapter and report background audio as unavailable.
