# 星屿剧场 I4-I5 完整复审报告

复审时间为 2026-12-18，覆盖私有源工作树、公开 staging checkout、I4/I5 应用 diff、公开 CI、release artifacts、golden、红果测试和剩余风险。复审为只读，没有修改应用代码、安装组件、连接设备或推送复审内容。

## 结论

I4 和 I5 当前实现已通过公开 CI。最新公开 run `50164542042` 对应公开提交 `9abd6ff`，Ubuntu、Windows 和 `verify-release-pair` 三个 job 全部成功。当前没有发现需要立即修复的生产代码缺陷。

## I5 播放和片库

- 详情页提供“继续观看”和“从头播放”。
- `Playback.select(..., startOver: true)` 在新的 progress session owner 下启动。
- `Library.beginProgressSession(..., resetProgress: true)` 在文件锁内清除指定分集进度，并递增 owner。
- 旧 owner 的迟到写入会返回 false，不能覆盖新会话。
- 待保存 checkpoint 在从头播放时被退休，不会重新写回旧进度。
- 测试覆盖 owner reset、旧 owner 拒绝、继续观看、从头播放和其他分集进度保留。
- 公开 CI 的 format、analyze、完整离线测试和 golden 比较均成功。

## I4 交付闭环

- Workflow 检查公开快照边界、已提交 golden 和 source fingerprint。
- Release manifest 记录 commit、run、LF 规范化 lockfile SHA-256、source tree SHA-256 和每个文件摘要。
- `verify-release-pair` 下载 Android 和 Windows artifact，核对同一 commit、run、source fingerprint、lockfile 摘要和完整文件哈希。
- Android verifier 检查两个 APK 的 ELF ABI。Windows manifest 检查 EXE/DLL PE x64。
- 私有和公开应用 source fingerprint 相同，均为 `386c0701ca2e4091e27a4d13c9a39187dddadaaf3c9f860727ad84de20eb9ed4`。
- Public snapshot check 通过。Mirror verifier 报告私有/公开 allowlist 为 82 对 81 个文件，唯一排除项是 `app/tool/render_local_test.dart`，其他文件无字节差异。

## CI 证据

公开 run `50164542042` 全部成功，包括 Dart format、Flutter analyze、public snapshot check、完整离线测试、21 张 golden 比较、Android 双 ABI、Windows Release 和播放器检查，以及 source identity/release-pair 校验。公开 artifact `visual-evidence`、`android-internal` 和 `windows-x64` 均未过期。

## 红果和视觉

- 红果 `TVSeries`、`TVSeason`、首集试看、跨剧身份、媒体错配、挑战页、试看撤回和进度落盘回归仍在。Fixture 不包含 Cookie、账号、签名执行、完整网页脚本或媒体字节。
- 21 张 golden 覆盖 7 种状态与 3 档尺寸，文件数量和 metadata 哈希通过。Golden 证明当前版本回归稳定，不证明与原版客户端逐像素一致。

## 未完成风险

| 等级 | 风险 | 当前证据 |
| --- | --- | --- |
| 高 | 私有 Actions 账务限制 | 私有 job 曾在 steps 前失败，需账户恢复后重跑私有 HEAD。 |
| 中 | Android 和鸿蒙实机 | CI 构建不能替代真实设备安装、播放和遥控验收。 |
| 中 | 本机 Windows 输入归因 | 隔离发布包曾未产生进度 owner，Computer Use 通道不可用，无法区分焦点输入和播放器问题。 |
| 低 | 原版截图缺失 | Golden 只能作为当前版本回归基准。 |
| 低 | 私有工作区未跟踪 Trellis/Codex 文件 | 未进入公开镜像，后续提交仍需避免误加。 |

## 本地检查

- `git diff --check` 通过。
- `node app/tool/check_remote_search.mjs` 通过。
- Release/source fingerprint Python 测试通过。
- Public snapshot、mirror verifier 和 release-pair artifact 验证通过。
- 本机没有 Flutter/Dart，Dart runtime 证据来自公开 CI。
