# 下一阶段迭代执行计划

## Phase 1. Live evidence

Status: completed in public run 51066675551 on commit fe9dbf7.

1. Trigger public `Build theater` with `live=true`.
2. Preserve run ID, unavailable candidate logs and successful Hongguo/Blender/HTTPS assertions.
3. Confirm the result is tied to the same source commit as the release artifact.

## Phase 2. Runtime maturity services

 Status: first slice implemented and verified. Crash evidence, update metadata check and read-only remote switch diagnostics are wired. Danmaku and follow notifications remain model-level, and update installation is deferred.

1. Add a Flutter error boundary that records redacted crash evidence and exposes a bounded diagnostics view.
2. Add update metadata fetch, HTTPS/version/SHA-256 validation and a visible update state without pretending to install unsupported platforms.
3. Add remote switch fetch/merge with revision and reason, keeping local playback available on failure.
4. Connect follow notifications and danmaku parsing to existing profile and playback state.
5. Add widget and service tests for success, failure, retry, redaction and unsupported states.

## Phase 3. CI and dual repository maintenance

Status: maintenance notes recorded in repository-maintenance.md. The public mirror remains the build authority while private Actions jobs fail before steps due to account quota.

1. Document public build authority, private Actions budget blocking, artifact retention and recovery after quota reset.
2. Add or update checks that prove public snapshot boundaries and artifact commit identity.
3. Keep task metadata, reports, caches and downloaded artifacts out of the public mirror.

## Phase 4. OHOS delivery

Status: blocked. DevEco SDK, hvigorw and ohpm exist, but no Flutter OHOS project/integration is present, `hdc list targets` is empty and the supplied device address is unreachable. No HAP or device run is claimed.

1. Confirm the available OHOS/DevEco toolchain and runner before claiming a build.
2. Add the OHOS native project boundary and package identity under `app/ohos` or the platform-specific project root.
3. Build a release HAP and generate a manifest containing package, version, commit, dependency lock digest, artifact path and SHA-256.
4. Run `verify_platform_manifest.py` against the real HAP.
5. Run device playback, pause, resume, profile storage and unsupported-capability checks, recording OS, device, architecture and build evidence.

## Validation commands

- `flutter test --no-pub tool/live_source_test.dart --reporter expanded`
- `flutter test --no-pub tool/live_hongguo_test.dart --reporter expanded`
- `flutter test --no-pub -d windows integration_test/stream_test.dart --reporter expanded`
- `flutter analyze --no-pub`
- `flutter test --no-pub`
- `python -m unittest discover -s app/test -p "*_test.py"`
- `python app/tool/verify_platform_manifest.py <real-ohos-manifest>`
- `python .trellis/scripts/task.py validate 12-22-next-iteration`

## Risk points

- Live source availability can change independently of the app. Preserve failures by stage and do not silently convert identity errors into unavailable candidates.
- Update installation is platform-specific and must not be represented as complete before Android, Windows and OHOS installers are separately verified.
- OHOS implementation cannot be validated from the current environment without a real toolchain or CI runner.
- Private CI budget remains an operational dependency.
