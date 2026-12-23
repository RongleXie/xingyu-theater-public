# 星屿剧场完整复审报告

审查日期：2026-12-22

## 结论

当前 Android 与 Windows 主交付链路可复核。公开 CI 运行 50947634811 对提交 64e01b8 已通过 Flutter analyze、离线测试、视觉基准复核、Android APK 构建、Windows Release、Windows 原生播放器和 release-pair 校验。公开 artifact 已下载到 `.artifacts/50947634811/`，manifest 中列出的文件 SHA-256 与本地副本全部一致。

私有仓库的最新 Actions 运行在 job 创建后立即失败，两个 runner 都没有执行 step。现有证据与此前账户 Actions 分钟耗尽状态一致。私有 CI 不能作为本轮构建证据，公开镜像承担了实际验证。

## 已验证

### 源码与工作区

- 私有 HEAD 为 `93b1907`，已与 `origin/main` 同步。
- 最新应用修复提交为 `f5a7d91`，公开镜像对应源码提交为 `64e01b8`。私有分支后续增加了 Trellis 归档和会话记录。
- 当前工作区仍有未跟踪的 Trellis 脚手架、AGENTS.md、分析报告和 `.artifacts/`。这些文件没有进入应用提交。
- Dart 格式检查通过，`git diff --check` 通过。

### CI 与构建产物

- 公开运行 `50947634811` 结论为 success。
- Android artifact 包含 ARM64 和 ARMv7 APK，Android release manifest 的 commit 和 run 字段与公开 CI 一致。
- Windows artifact 包含 `xingyu.exe`、Flutter runtime、插件 DLL、`data/flutter_assets` 和 Windows release manifest。
- 本地对 Android manifest 和 Windows manifest 中列出的所有文件重新计算 SHA-256，结果全部匹配。
- 本地 Python unittest 运行 3 个测试并通过，Python compileall 通过。
- OHOS 清单校验脚本和 Python manifest 测试可运行，但没有 OHOS HAP 构建产物。

### 代理、播放和下载

- Hongguo、Blender 和下载器使用当前 profile 的 `ProxySettings`。
- `ProxyImage` 将海报请求接入 profile 代理，手动和直连模式使用 profile-scoped `HttpClient`，代理错误不会静默改为直连。系统模式保留系统环境代理行为。
- `MediaProxyServer` 为原生播放器提供 loopback relay，转发来源请求头、Range 请求和 206 响应头。`Playback` 在后端释放时关闭 relay。
- 代理认证、图片失败脱敏、Range、Content-Range、来源请求头和路由释放有本地测试。
- Android loopback 明文配置已通过公开 Android lint。

### 用户数据与权限

- profile 文件和每个用户独立的 `profiles/<id>/library.json` 路径已存在。
- 站源访问通过 `canAccessSource` 控制，下载入口检查用户下载权限和站源权限。
- 片库导出默认不包含代理凭据，代理设置重启后可恢复。
- 旧片库迁移、损坏隔离、锁文件、并发写入和进度会话已有测试覆盖。

## 风险与缺口

### P1：OHOS 仍未形成可发布链路

当前 `app/ohos/` 只有 README、示例 manifest 和验证脚本。没有真实 HAP、OHOS 原生播放器、DevEco/SDK 构建或真机证据。若 OHOS 是当前发布目标，这一项阻断发布。若 Android/Windows 是当前目标，则记录为明确延期项。

### P2：成熟能力停留在数据模型或测试层

`CrashEvidenceStore`、`UpdateManifest`、`RemoteSwitchVerdict`、弹幕解析和追剧通知模型有代码和单元测试，但没有完整接入启动流程、远程服务、系统通知或更新安装流程。当前诊断页显示能力状态，但这些服务本身不是完整产品闭环。

### P2：直播源验证未包含在本次成功 CI

成功运行的 Windows job 中，Blender live、Hongguo ranking/preview 和 native HTTPS stream 检查均被跳过，因为本次运行没有 `live` 输入或 `[live]` 提交标记。离线测试和 Windows 原生本地播放通过，公网红果和 Blender 实时源仍需要单独 live run 证据。

### P2：私有 CI 无法作为当前验证通道

私有运行 `50947138872` 的 Ubuntu 和 Windows job 均在 step 为空时失败。公开镜像目前可用，但双仓的私有 CI 预算和触发策略仍需要维护方案。

### P3：工作区临时文件未清理

`.agents/`、`.codex/`、`.trellis/` 初始化文件、AGENTS.md、技术分析报告和 `.artifacts/` 当前未跟踪。它们没有污染应用提交，但会让工作区长期显示 dirty。

## 后续建议

1. 如果目标包含鸿蒙，单独建立 OHOS 工具链任务，产出真实 HAP、清单和设备证据。
2. 将崩溃证据、更新、远程开关、通知和弹幕拆成运行时接入任务，避免把模型测试当作功能完成。
3. 手动触发一次公开 CI `live=true`，记录 Hongguo、Blender 和 HTTPS 播放证据。
4. 私有仓库配置 Actions 预算或把构建职责固定在公开镜像，避免误把空 job failure 当源码失败。
5. 复审结束后清理或移动 `.artifacts/` 与 Trellis 辅助文件，保持工作区可读。

## 证据

- 公开 CI：`https://github.com/RongleXie/xingyu-theater-public/actions/runs/50947634811`
- 本地 Android artifact：[.artifacts/50947634811/android-internal](../../.artifacts/50947634811/android-internal)
- 本地 Windows artifact：[.artifacts/50947634811/windows-x64](../../.artifacts/50947634811/windows-x64)
- 公开快照检查：`Public snapshot allowlist check passed for 185 tracked files`
- 私有失败运行：`https://github.com/RongleXie/xingyu-theater/actions/runs/50947138872`
