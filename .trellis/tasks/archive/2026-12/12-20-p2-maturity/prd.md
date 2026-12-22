# P2 成熟应用能力

## Goal

补齐多用户权限、代理诊断、更新、画中画投屏弹幕统计通知和 OHOS 发布链路

## Requirements

- 增加多用户、管理员权限、站源访问控制和用户数据隔离。
- 增加代理配置、诊断报告、崩溃证据、应用更新和可控远程停用。
- 增加弹幕、弹幕样式、片头片尾跳过、画中画、投屏、观看统计、追剧通知和日历提醒。
- 增加 OHOS 原生工程和统一发布清单，平台差异有明确降级行为。

## Acceptance Criteria

- [ ] 用户切换后不能读取或写入其他用户的追剧、历史、下载和偏好。
- [ ] 诊断输出会脱敏 URL、令牌、Cookie、密码和站源凭据。
- [ ] 当前用户的代理模式覆盖站源元数据、在线海报、在线播放与 Range 请求、下载；代理失败会明确显示，不能静默改为直连。
- [ ] 播放增强能力在不支持的平台显示明确不可用状态。
- [ ] OHOS 构建清单、包身份和动态库检查可在公开或指定工具链中复核。

## Dependencies

- 依赖 P0 的数据和媒体边界，依赖 P1 的多线路、后台播放和终端适配。

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
