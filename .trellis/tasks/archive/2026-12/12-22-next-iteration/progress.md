# 下一阶段迭代进度

## Completed

- Live source evidence: public run 51066675551 on commit fe9dbf701be67d8d1ab1257c3b4dcd6b485269aa passed Blender catalog/ranges, Hongguo rankings/preview range, native HTTPS playback and resume, analyze, offline tests, visual checks, Windows/Android builds and release-pair verification.
- Runtime maturity first slice: commit 2959d06 adds profile-scoped crash evidence capture, diagnostic count, HTTPS update-manifest metadata check and read-only remote switch diagnostics. Settings links are available. Commit 7e062dd fixes the async dialog lifecycle lint.
- Crash evidence read/modify/write now serializes by absolute path in-process and uses a sibling lock file across processes. Added a 40-writer regression. A widget-level error-boundary test was removed after timing out in CI. Redaction remains covered by CrashEvidenceStore service tests.
- Local checks: Dart formatting clean, pure Dart analyze for maturity services clean, Python tests pass (3), compileall passes and diff check passes.
- Public CI run 51096523185 passed Flutter analyze, offline tests, visual checks, Android/Windows builds and release-pair after the crash concurrency changes.

## Partial or blocked

- Danmaku parsing and follow notification models remain unconnected to playback overlay or OS notification services. The disabled capability control remains truthful.
- Update checking currently validates metadata/version only. No package download, artifact digest comparison or platform install flow exists.
- Remote switch diagnostics parse one supplied HTTPS endpoint and display the verdict. They are read-only and do not implement a production multi-source policy.
- DevEco Studio, OHOS SDK and hdc exist locally, but the repository has no Flutter OHOS project/custom Flutter OHOS integration. `hdc list targets` is empty, and the prior device endpoint 192.168.1.7:42315 is unreachable. Flutter OHOS SDK 3.50.0+ohos-1.4.3 is now available in an external temp checkout and generated an OHOS project template. HAP build reached auto-signing, but stopped because Windows symlink support/Developer Mode and Huawei AGC login are required. No real HAP or device evidence exists yet.
- Private Actions runs continue to fail before any job step because the account Actions budget is exhausted. Public CI remains the build authority.

## Evidence

- Live run 51066675551 passed the live lane on Windows and the main build/test lanes.
- Full run 51062689101 passed the non-live build and release-pair lanes.
- OHOS probes found DevEco SDK at F:/iSoftware/iProgramSoft/HarmonyOS/DevEco Studio/sdk. `hdc` returned an empty target list and TCP to 192.168.1.7:42315 failed.
- The OHOS directory still contains only README.md and manifest.example.json.

## Next

1. Keep the current read-only update and remote diagnostics marked as partial until install/policy semantics are designed.
2. Add a real danmaku source and an in-app follow update surface before claiming those capabilities complete.
3. Enable the required Windows symlink permission and complete Huawei AGC debug signing, then build a real HAP. Connect a HarmonyOS device before claiming device evidence.
4. Keep OHOS and the model-only notification/danmaku capabilities explicitly open as follow-up work.
