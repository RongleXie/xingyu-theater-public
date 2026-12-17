# 复审设计

## 复审边界

复审以私有工作树 `main` 和公开 staging checkout 的 `main` 为输入。只读取 Git、GitHub Actions、已下载的 CI 产物、源码、测试、fixture、golden 和任务记录。`.agents/`、`.codex/`、`.trellis` 运行时文件和 `.toolchain` 保留为本地工作区，不纳入公开镜像结论。

## 证据分层

1. 源码与测试用于判断实现契约和覆盖关系。
2. CI run/job/step 用于判断格式、analyze、测试、构建和 live 行为。
3. manifest、SHA-256、PNG 尺寸和 metadata 用于判断产物是否对应同一提交。
4. 设备和工具日志单独记录，不能由 CI 结果代替。

## 结论规则

- 成功 CI 才能证明对应 workflow 步骤在固定 runner 上通过。
- manifest 的提交和 run 必须与复审目标一致，才接受产物证据。
- golden 只证明当前版本回归稳定。没有同版本原版截图时不下原版像素一致结论。
- Windows 本机输入未产生进度时标记为未归因风险，不能写成播放器失败或通过。
- 私有 Actions 在 job 前被账务阻断时，记录为环境阻断，不归因于源码。

## 只读输出

复审报告写入本任务的 `review.md`，并在任务 PRD 中保留验收结论。发现需要代码改动的问题时只记录路径、证据和建议，不在本任务修改应用。
