# P2 technical design

## Profiles and permissions

Store profiles in a versioned local envelope. Every repository read and write carries a profile ID or uses a profile-scoped repository instance. The administrator controls source visibility and download permission. Switching profile invalidates playback, remote pairing and background tasks from the previous profile.

## Operations

Add redacted diagnostics, crash evidence, proxy configuration and update metadata as separate services. Network failures use cached metadata and visible retry states. Credentials and tokens never enter logs, exports, golden fixtures or public snapshots.

## Proxy routing

Load the proxy policy from the active profile and apply it to source metadata, online posters, native HTTP media and downloads. Poster requests use a profile-scoped Dart HTTP client. Native media uses a loopback relay backed by a Dart `HttpClient`, preserving source headers and forwarding Range requests and range response headers. A playback backend owns its relay route and releases it on dispose. Invalid manual settings and upstream failures remain visible and never fall back to direct access. Do not log full URLs or proxy credentials.

## Playback features

Danmaku, skip ranges, PiP and cast are optional capabilities on the shared playback session. Unsupported platforms expose disabled controls with a reason. Statistics and follow notifications consume the existing history and following events instead of duplicating storage.

## OHOS delivery

Add a platform package boundary and a release manifest verifier. The application behavior remains driven by the shared Flutter domain layer, with OHOS-specific media surface, package identity and artifact checks isolated under platform code and CI scripts.
