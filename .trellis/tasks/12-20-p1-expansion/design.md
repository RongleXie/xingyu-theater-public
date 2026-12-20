# P1 technical design

## Source adapter

Define a small `SourceAdapter` contract with source ID, capabilities, list, detail, and resolve methods. Adapters return the shared P0 content model and never write raw network payloads into UI state. The first additional source must use public fixture data and an explicit license boundary.

## Playback expansion

A detail can expose multiple `PlayLine` values and seasons. The playback session selects a line and season by stable IDs, keeps the previous playable session while a new line loads, and emits a recoverable error when all lines fail. Preloading uses the same media plan as active playback and is cancelled on generation changes.

## Device surfaces

Keep one domain model and add form-factor-specific shells for phone, pad, window, and television. Focus behavior is explicit for TV. System media commands and background audio are routed through a small platform service with no-op behavior where the platform lacks support.
