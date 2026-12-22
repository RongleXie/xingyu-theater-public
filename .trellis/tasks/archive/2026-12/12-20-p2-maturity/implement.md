# P2 implementation plan

1. Introduce profile records, access checks and migration tests.
2. Add proxy, diagnostics, crash evidence, update metadata and remote switch services.
   - Route the active profile proxy through source metadata, poster images, native HTTP media and downloads. Verify media Range behavior with a local proxy fixture.
3. Add danmaku, skip ranges, PiP, cast, watch statistics, follow notifications and calendar state behind capabilities.
4. Add OHOS package scaffolding, release manifest and platform-specific verification hooks.
5. Expand redaction, lifecycle, permission and unsupported-platform tests.
6. Run full offline tests, static checks and platform CI checks that are available.

## Progress update — 2026-12-21

- [x] Persist manual proxy mode, endpoint and optional Basic credentials in the active profile library.
- [x] Apply the active profile proxy to Hongguo, Blender and downloads.
- [x] Omit proxy settings from library exports so a new profile does not inherit a private endpoint or credentials.
- [x] Fail closed when a persisted manual proxy configuration is invalid.
- [x] Add coverage for proxy preference restart, export isolation, proxy-routed downloads and invalid-proxy rejection.
- [x] Route online poster bytes through the active profile proxy for discovery, Blender details and Hongguo details.
- [x] Route native HTTP playback through a loopback relay that preserves source headers and Range response headers.
- [x] Add poster and media relay fixtures for proxy authentication, failure redaction, Range forwarding and route disposal.
- [x] Show disabled PiP, cast and danmaku controls with an explicit unsupported reason.
- [ ] Run Flutter analysis and the app test suite in the public CI environment. Flutter is unavailable in the local environment.
