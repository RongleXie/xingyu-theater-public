# 星屿剧场再次完整复审

## 目标

只读复核当前 HEAD、私有与公开仓库、CI、红果 live、设备验收、Trellis 状态和未跟踪工作区资料，确认当前版本是否可进入下一阶段发布验收。

## 范围

- 当前应用代码和最近 CI 变更是否通过已有检查。
- 私有和公开仓库的 SHA、workflow、产物和并发取消行为。
- 红果榜单、详情、试看以及反爬挑战响应。
- Android、Windows、鸿蒙设备验收证据。
- F1、F2、F3 的完成度和外部阻断。
- Trellis 任务归档状态、未跟踪文件和公开镜像边界。

## 已知输入

- 私有 HEAD `502b344`，公开镜像 workflow 已有成功的非 live 运行。
- 私有 Actions 仍曾在 job step 前失败。
- 红果详情研究记录显示当前请求返回反爬挑战页。
- 本地没有 Flutter SDK，CI 是构建和测试的主要证据。

## 验收标准

1. 给出当前 HEAD、私有和公开 CI 最新运行号及 job 结论。
2. 区分代码失败、账户阻断、红果源阻断和设备缺失。
3. 核对公开镜像没有敏感或内部工作流资料。
4. 给出 F0/F1/F2/F3 的已完成项、未完成项和下一步优先级。
5. 记录 Trellis 当前任务和工作区状态。
6. 本轮不修改应用代码、不推送、不改变仓库可见性。

## 输出

按严重度提供审查报告，附命令、文件、提交和运行号证据。

## Notes

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
