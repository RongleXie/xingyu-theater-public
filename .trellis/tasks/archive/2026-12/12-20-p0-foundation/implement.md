# P0 implementation plan

1. Add stable media/content value objects and adapter methods without changing existing local playback.
2. Refactor Hongguo preview resolution to produce the shared media plan.
3. Add `DownloadStore`, job state transitions, atomic file writes, resume support for local HTTP fixtures, and a minimal downloaded-library screen entry.
4. Add library export/import APIs and UI actions with validation and failure messages.
5. Add focused tests for media selection, content compatibility, download transitions, restart recovery, export/import validation, and existing playback behavior.
6. Run format, analyze, targeted tests, full offline tests, golden tests, and Windows checks available in the environment.

## Risk points

- Keep `Playback` generation and progress-session guards intact during the media-plan refactor.
- Never overwrite a valid library or completed download with a partial file.
- Avoid introducing network calls into offline widget tests.
- Preserve the public snapshot exclusions and existing fixture boundaries.
