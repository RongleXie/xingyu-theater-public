# 复审执行清单

1. 记录私有 HEAD、origin/main、公开 main、工作树和公开 allowlist 差异。
2. 扫描公开树的 Trellis/Codex/临时工具、缓存、密钥和报告路径。
3. 读取最新公开成功 run 的 jobs、步骤和 workflow revision，另记失败或取消 run 的原因。
4. 核对红果生产解析器、captured fixture、测试用例和 live 结果，确认不保存媒体 URL。
5. 统计 21 张 PNG 的名称、尺寸、SHA-256，并核对 visual metadata 的 commit、run、Flutter revision、字体和 lockfile 摘要。
6. 下载最终普通 push 的 Android 与 Windows artifact，核对 manifest、源码提交、run、文件清单和 SHA-256。
7. 复核设备与本机验证缺口、私有账务阻断和原版截图不可用事实。
8. 写入 `review.md`，执行 `git diff --check`、远程搜索检查和 JSON/Python 证据脚本。

## 停止条件

复审结论覆盖所有验收项、剩余风险有等级和证据、工作区未产生应用改动后停止。不要运行 `task.py start`，不要提交或推送应用变更。
