# P1 implementation plan

1. Add the source adapter interface and a fixture-backed second public source.
2. Extend detail data with lines, seasons and media candidates.
3. Add line/season selectors and preloading, then connect Android and Windows system media sessions to background playback and playback commands.
4. Split discovery data from the red fruit presentation while keeping existing Hongguo status and retry UI.
5. Add phone/pad/TV layout tests, focus tests, golden updates only when behavior changes are approved.
6. Run full offline tests, golden tests, format, analyze and available platform checks.

## Progress update — 2026-12-21

- [x] Add an Android/Windows system media adapter that publishes the current episode and playback state, and routes OS play, pause, stop, seek, previous, and next commands to the shared player.
- [x] Preserve already-started playback when the app enters the background. Suppress autoplay when a load finishes after the app was backgrounded.
- [x] Keep unsupported platforms on a no-op adapter and expose their unsupported background-audio status.
- [x] Add playback coverage for background continuation, system commands, progress, and session teardown.
- [x] Run Flutter analysis, offline/widget tests, and Windows/Android builds in public CI. Public run 50819218026 passed after rerunning the failed Windows playback check.
