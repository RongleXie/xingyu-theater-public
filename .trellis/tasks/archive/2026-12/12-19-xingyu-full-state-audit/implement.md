# 全量状态复审执行步骤

1. 收集 `git status`、分支、远端、ahead/behind 和领先提交文件清单。
2. 读取私有和公开仓库元信息、HEAD、最新 Actions runs 和失败日志。
3. 运行公开快照边界检查、mirror verifier、源码 fingerprint 和远程搜索检查。
4. 对照 I6-I8 计划逐项查看关键实现与测试。
5. 盘点本地 APK/EXE、dist/toolchain、临时脚本、截图、Trellis/Codex 文件以及公开仓库跟踪边界。
6. 检查 CI artifacts/release manifests 的提交和哈希证据。
7. 编写包含证据表、漂移解释、风险和建议的复审报告。

本任务不改应用、CI、依赖、golden 或远端，不清理任何文件。
