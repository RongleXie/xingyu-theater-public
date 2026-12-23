# 下一阶段迭代技术设计

## Delivery lanes

本轮包含四条可独立验收、按依赖顺序执行的交付线。

1. Live source evidence. 通过公开 workflow 的 `live=true` 入口验证 Blender、Hongguo、HTTPS Range、原生暂停和续播。
2. Runtime maturity. 将现有崩溃证据、更新清单、远程开关、弹幕和追剧通知模型接入应用入口，保持失败可见并避免重复存储。
3. Repository and CI maintenance. 记录私有额度阻塞、公开镜像构建职责、artifact 保留和双仓边界，确保 CI 结果可追溯。
4. OHOS delivery. 增加 OHOS 原生工程边界、包身份、HAP 构建和 manifest 校验，并在工具链可用后做设备播放验收。

## Runtime data flow

```text
Bootstrap
  -> profile-scoped services
  -> diagnostics / crash evidence / remote switch / update metadata
  -> Lounge settings and playback controls
  -> visible success, retry or unsupported state
```

- Crash evidence is recorded at the Flutter error boundary and exposed through diagnostics with redaction.
- Update metadata is fetched only from HTTPS, validated by version and SHA-256, then shown as an explicit update action. Installation remains platform-specific.
- Remote switch verdicts are merged by revision and cannot silently disable local playback. A disabled result shows the reason and keeps local data readable.
- Danmaku and follow notifications consume existing playback/following events. They do not create a second history store.

## OHOS boundary

- Shared Flutter code owns catalog, profile, library, proxy policy and capability reporting.
- OHOS native code owns package identity, media surface, HAP packaging and platform checks.
- Unsupported PiP, cast, danmaku or background playback states remain visible when native implementations are unavailable.
- Release manifest contains platform, package, commit, dependency lock digest, artifact path and SHA-256.
- The OHOS lane is blocked until a specified DevEco/OHOS toolchain or CI runner can produce a real HAP.

## CI and repository boundary

- Public CI remains the build authority while private Actions minutes are exhausted.
- Live verification is manually triggered and its run ID is recorded with the release evidence.
- Public snapshot checks reject private task files, secrets, caches and raw samples.
- Artifact retention includes Android, Windows, manifests and visual evidence.

## Rollout and rollback

- Merge runtime services behind existing settings or capability controls.
- Keep local playback and local library usable when remote services fail.
- Ship OHOS only after HAP manifest verification and device playback evidence.
- Revert each lane by its own commit group if CI or platform verification fails.
