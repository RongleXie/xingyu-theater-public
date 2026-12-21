# 完成 P0-P2 功能闭环

## Goal

将 xingguo 从红果试看客户端扩展为具备完整媒体、内容、下载、数据管理、多平台和运维能力的多阶段版本

## Requirements

- P0 建立完整的媒体、在线内容、下载和片库迁移基础。
- P1 在 P0 数据模型之上增加受限站源、分季/多线路、预加载/后台播放和终端适配。
- P2 增加多用户、权限、代理、诊断、更新、弹幕、投屏、画中画、统计、通知和 OHOS 发布能力。
- 每个阶段必须有独立任务、测试和可复核的验收报告。
- 现有红果公开首集、离线片库、Windows 播放、局域网遥控和 library.json 兼容性必须保留。

## Acceptance Criteria

- [ ] P0、P1、P2 子任务均有已实现代码、测试和归档记录。
- [ ] 现有公开 CI 离线测试、golden、Windows 检查和 release-pair 校验持续通过。
- [ ] 版本升级能读取既有片库，损坏或不兼容数据有可见错误和恢复路径。
- [ ] 每一阶段的新增能力有对应的失败、重试、并发或生命周期测试。
- [ ] 公开镜像边界和双仓维护策略持续通过。

## Current implementation evidence

- P0 commits afc13a5 and archived task 12-20-p0-foundation add shared media plans, download persistence with HTTP Range resume, library export/import and Hongguo source metadata.
- P1 commits cce652d and 7350af9 add source adapters, fixture-backed second source, line/season contracts, media headers, preload and system playback commands.
- P2 commits a5fed73, c5d70fb, c188891 and 7cea661 add profile storage, profile-scoped library paths, diagnostics redaction, capability gates, update manifest validation, skip/statistics helpers and platform manifest checks.
- Flutter CLI, Android SDK, Microsoft C++ Build Tools, OHOS toolchain and real devices are unavailable in the current environment. Flutter-specific tests and platform builds remain external validation items.
- Additional source-level fixes after the first phase commits now add real download cancellation/resume UI, line/season switching, profile permissions and source-aware LAN filtering. These working-tree changes still require one reviewed integration commit.
- The remaining platform release gap is explicit in code and docs. OHOS has a manifest boundary and verifier, while the native HAP toolchain and real device build remain external validation work.

## Constraints

- Android SDK、微软 C++ Build Tools 和 Android/鸿蒙真机不在当前环境中，依赖公开 CI 或后续设备验收。
- 不复制 guoapp 的私有凭据、站源密钥、受版权限制的媒体或未授权代码。
- P0 先使用可公开验证的 MP4/HTTP 适配器，复杂的 m3u8 解密和脚本运行时必须有独立安全边界。
- 任何破坏现有 `library.json`、红果缓存或遥控协议的改动都必须先增加迁移测试。

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
