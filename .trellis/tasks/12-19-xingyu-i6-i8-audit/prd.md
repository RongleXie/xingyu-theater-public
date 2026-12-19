# 星屿剧场 I6-I8 完整复审

## Goal

只读审查 I6-I8 源码、双仓同步、公开 CI、验收证据、临时文件和剩余风险

## Background

- I6-I8 已经完成实现并归档，私有仓库 main 当前包含应用、规范和任务收尾提交。
- 公开镜像用于 Flutter、Android、Windows 和 release-pair CI。
- 本次复审不修改应用代码、不推送、不安装系统组件。

## Requirements

- R1 核对 I6 红果发现、缓存状态、失败重试、详情返回和稳定焦点的实现与测试。
- R2 核对 I7 seek、speed、状态反馈、session/generation 校验、网页控制和测试。
- R3 核对 I8 语义节点、焦点隔离、三档 golden 和可访问性测试。
- R4 核对私有仓库与公开镜像的 allowlist、源码指纹和公开边界。
- R5 核对最新公开 CI 的 format、analyze、offline、golden、Android、Windows、播放器和 release-pair 结果。
- R6 列出未完成事项，包括实机验证、账务限制、临时文件和任何新风险。

## Acceptance Criteria

- [ ] 每项 I6-I8 验收标准都有当前源码或测试证据，或明确标记为未证实。
- [ ] 双仓同步检查、公开快照边界检查和最新 CI 结果均有命令或运行号证据。
- [ ] 复审报告区分已证实、部分证实、未证实和外部阻塞。
- [ ] 不修改应用代码，不推送，不安装系统组件。
- [ ] 复审完成后记录剩余风险和后续建议。

## Out of Scope

- Android、鸿蒙和 Windows 实机交互验收。
- 修改产品功能、golden 图片、CI 配置或依赖版本。
- 清理用户未明确要求删除的工作区文件。

## Key Decisions

- 以当前私有 checkout 和 `origin/main` 作为私有证据，以 `RongleXie/xingyu-theater-public` 的最新完成运行作为公开交付证据。
- 只读命令可以运行。任何会修改应用、CI、golden、依赖、远程仓库或未跟踪文件的操作都不在本任务内。
- 工作区中的 Trellis、Codex、分析报告和历史临时目录只记录状态，不在本轮删除。

## Risks and Deferred Items

- 私有 CI 可能继续受账户账务限制影响，需要与公开 CI 证据分开记录。
- Android、鸿蒙和 Windows 实机交互不由本轮 CI 结果替代。
- 公开镜像与私有仓库的提交指纹、allowlist 和工作流路径需要在复审阶段重新计算。

## Open Questions

无阻塞问题。复审结论依据仓库和 CI 证据给出，无法证实的项目标记为未证实。

## Notes

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
