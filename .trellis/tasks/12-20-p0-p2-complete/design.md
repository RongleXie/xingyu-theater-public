# P0-P2 integration design

The three phases share one versioned domain boundary. P0 owns content identity, media plans, download jobs and profile snapshots. P1 consumes those contracts for source adapters, lines, seasons and device surfaces. P2 adds profile access control, optional platform capabilities and operations around the same repository and playback session.

Stable IDs are required for source, drama, season, episode, media line and download job. JSON readers accept old records and ignore unknown fields. Writes are serialized and atomic. UI layers observe domain notifiers and never parse raw network responses.

The release gate is cumulative. Each phase must pass the existing offline and golden suite before the next phase starts. Platform-specific features degrade to visible unsupported states when the current build target lacks the capability.
