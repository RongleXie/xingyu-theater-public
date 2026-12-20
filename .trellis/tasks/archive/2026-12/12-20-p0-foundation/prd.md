# P0 基础产品闭环

## Goal

补齐媒体后端、在线剧集模型、下载队列和片库导出恢复

## Requirements

- 让播放后端能够表达媒体地址、请求头、清晰度、线路、字幕和可恢复错误。
- 扩展在线内容模型，支持 source、series、season、episode、media 的稳定 ID 和多条媒体候选。
- 增加持久化下载队列、暂停/继续/重试、进度、完成记录和已下载片库。
- 增加片库导出/导入，保留现有 library.json 版本、锁和损坏隔离机制。
- 红果适配器继续支持公开首集试看，旧数据和本地剧目继续可播放。

## Acceptance Criteria

- [ ] 单元测试能验证媒体计划选择、错误恢复和版本兼容。
- [ ] 下载任务在重启后保留状态，可暂停、继续、重试和删除。
- [ ] 导出的片库能在空目录导入，错误文件不会覆盖当前片库。
- [ ] 公开 CI 离线测试、golden 和 Windows 播放检查通过。

## Out of scope

- 本阶段不引入 CatVod/Python/JS 脚本执行引擎。
- 本阶段不实现多用户、代理、弹幕、投屏和 OHOS。

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
