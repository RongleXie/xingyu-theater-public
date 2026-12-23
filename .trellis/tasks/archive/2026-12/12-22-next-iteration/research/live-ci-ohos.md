# Research: live CI and OHOS delivery

- Query: inspect live-source CI evidence, artifact/repository boundaries, OHOS project/toolchain availability, and implementation boundary for the next iteration
- Scope: mixed internal repository and GitHub Actions evidence
- Date: 2026-12-22

## Findings

### Live CI workflow and successful evidence

- `.github/workflows/build.yml:206-224` gates Blender, Hongguo and native HTTPS checks on Windows behind `inputs.live` or a `[live]` commit marker.
- `app/tool/live_source_test.dart` loads the Blender public catalog, verifies every listed episode, requests `bytes=0-4095`, requires HTTP 206, a `Content-Range` beginning with `bytes 0-4095/`, exactly 4096 bytes and an MP4 `ftyp` header.
- `app/tool/live_hongguo_test.dart` loads all eight Hongguo ranks, requires an ordered union of IDs, checks up to five detail candidates, validates the first listed episode, then requires an HTTP 206 MP4 range and `ftyp` header. Upstream-unavailable errors are logged by stage and may advance to the next candidate. Identity and malformed-page errors remain failures.
- Public run `50988357184` on commit `64e01b8fba28a726b7a017a1e9782fe77aae7b13` completed successfully. Its Windows job passed `Check Blender catalog and MP4 ranges`, `Check Hongguo rankings and preview range`, and `Exercise native HTTPS playback and resume`. Its Ubuntu job passed analyze, offline tests, visual checks and Android build. `verify-release-pair` also passed.
- A later manually triggered run `50990464674` on the same commit failed in `Exercise Windows player` before the live steps. The Ubuntu side passed analyze, offline tests and Android build. This shows native Windows playback remains sensitive to runner timing/environment even when the previous full live run passed.

### Artifact and repository boundaries

- Successful live-capable run `50988357184` was on the public mirror and used the same source commit as the validated release line.
- The public workflow runs `tool/check_public_snapshot.py --public-root ..` on Linux. The latest successful public snapshot check reported 185 tracked files allowed.
- `verify-release-pair` downloads `android-internal` and `windows-x64` artifacts and calls `app/tool/verify_release_pair.py` with the run commit and run ID. This binds artifact identity to the CI commit.
- The private repository runs `50947138872` failed immediately with empty step arrays for both Ubuntu and Windows jobs. No private build evidence exists for that commit. Earlier session evidence attributes this to the exhausted Actions minutes budget.

### OHOS toolchain and project state

- `app/ohos/` contains only `README.md` and `manifest.example.json`. There is no OHOS native project, `hvigorw`, module manifest, HAP, signing configuration, or device test.
- `app/ohos/README.md` explicitly says native media implementation is a later OHOS toolchain task. It defines package identity `studio.xingyu.xingyu`, HAP path and SHA-256 requirements, and unsupported capability fallback.
- `app/tool/verify_platform_manifest.py` validates manifest version, platform, nonempty package, artifact paths confined below the manifest directory, artifact existence and SHA-256. `app/test/verify_platform_manifest_test.py` only tests a temporary fake `.hap` byte file and hash mismatch behavior. It does not prove an OHOS build.
- Local environment has `hdc.exe` at `F:\iSoftware\iProgramSoft\HarmonyOS\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe`, and `DEVECO_SDK_HOME` is set to `F:/iSoftware/iProgramSoft/HarmonyOS/DevEco Studio/sdk`.
- `hdc list targets` returned `[Empty]`. No connected HarmonyOS device is available.
- A recursive search under the configured SDK found only the `default` SDK directory and the `hdc.exe` tool. No `hvigorw`, `ohpm`, or OHOS application project was found in the repository. This is enough to inspect device connectivity tooling, not enough to build a HAP.
- `flutter`, `hvigorw` and `ohpm` were not available as shell commands. The local machine has Dart, but no local Flutter SDK for full app analysis.

### Recommended implementation boundary

1. Treat run `50988357184` as the current live-source evidence and preserve its run ID in release notes.
2. Keep live tests as an explicit manual CI lane. A later failure in Windows native playback must be recorded separately because it can block downstream live steps without invalidating the prior successful run.
3. Implement OHOS only after obtaining a real DevEco/HarmonyOS project template or a designated CI runner. The minimum OHOS deliverable is a native project, HAP artifact, generated manifest with commit and lock digest, manifest verification, and device evidence from `hdc`.
4. Do not claim OHOS completion from the current example manifest or fake-HAP Python test. Keep shared Flutter capability reporting and unsupported-state UI independent from native OHOS delivery.

## Related specs

- `.trellis/spec/frontend/quality-guidelines.md` sections `Live release checks`, `System media session and background playback`, and `Profile-scoped proxy routing`.
- `.trellis/tasks/12-22-next-iteration/prd.md`, `design.md`, and `implement.md`.

## Caveats / Not Found

- The successful run `50988357184` proves the live checks on one hosted runner at one time. It does not prove persistent upstream availability or HarmonyOS behavior.
- The manually triggered run `50990464674` was still on the same source commit but failed before live checks in the Windows player stage. Any release process should retain both run IDs and their stage-specific outcomes.
- No OHOS HAP, package signing identity, native media surface, or connected device was found locally.

## Correction from direct environment probes

DevEco Studio does include hvigorw and ohpm executables, and the OpenHarmony SDK includes hdc.exe. They are installed locally but are not on PATH. The missing pieces are the Flutter OHOS adaptation/project in this repository and an available target device. hdc list targets returned an empty list, and TCP to 192.168.1.7:42315 failed. No HAP was built.
