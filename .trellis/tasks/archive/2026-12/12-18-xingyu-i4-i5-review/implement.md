# 复审设计与执行

复审只读取 Git、源码、测试、CI 日志、artifact、manifest 和任务记录。结论必须区分代码行为、CI runner 行为和真实设备行为。

1. 核对仓库提交、allowlist、source fingerprint 和公开快照。
2. 核对 I5 播放重置路径和回归测试，确认旧 owner 不能覆盖新 owner。
3. 核对 I4 workflow 的 public snapshot、golden 门控和 release-pair 汇总。
4. 复跑本地 Python、JSON、mirror、manifest 和远程搜索检查。
5. 读取最新公开 CI run，记录成功、失败和被修复的历史。
6. 写入 review.md，完成验收表和风险分级。

停止条件是报告覆盖所有验收项，工作树没有新的应用改动。
