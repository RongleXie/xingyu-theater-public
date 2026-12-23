# 完整复审执行计划

1. 建立当前 Git、双仓和未跟踪文件快照。
2. 读取 P0、P1、P2 任务归档、质量规范、发布清单和公开 CI 结果。
3. 审查启动、片库、profile、站源、下载、播放、远控和代理调用链。
4. 审查构建 artifact、manifest、提交哈希和 SHA-256 配对。
5. 审查 PiP、投屏、弹幕、通知、更新、崩溃证据和 OHOS 的运行时接入程度。
6. 运行只读验证命令，包括 Git 状态、Python manifest 测试、Dart 可用模块分析、artifact 文件摘要和 Trellis 校验。
7. 将发现写入复审报告，按 P0–P3 分级，给出证据和下一步建议。
8. 在报告中明确本地工具链限制、公开 CI 通过范围和私有 CI 账务限制。

## Validation commands

- git status --short
- git log --oneline --decorate
- git remote -v
- gh run list and gh run view
- python -m unittest discover -s app/test -p "*_test.py"
- python -m compileall -q app/tool app/test
- python app/tool/verify_platform_manifest.py <manifest> where applicable
- git diff --check
- python .trellis/scripts/task.py validate 12-22-full-review

## Stop condition

复审完成后提交只读报告和明确的风险清单。不得在本任务中修改应用代码、改变仓库可见性或新增构建功能。
