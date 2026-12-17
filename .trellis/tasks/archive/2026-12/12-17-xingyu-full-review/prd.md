# 星屿剧场完整复审

## Goal

对当前私有源仓库和公开镜像做一次只读交付复审，确认前四批 R0–R3 的证据仍然可追溯，并列出剩余风险。

## Scope

- 核对私有 `main`、公开 `main`、最近提交和工作树状态。
- 核对公开镜像 allowlist，不把 Trellis、Codex、临时工具、缓存、报告、密钥或发布产物带入公开仓库。
- 复核红果生产解析器、captured fixtures、身份和媒体校验，以及已有 live CI 证据。
- 复核 21 张视觉基准图的数量、尺寸、哈希和 metadata。
- 复核最终普通 push 的 Android、Windows manifest、源码提交、run ID 和文件哈希。
- 复核公开 CI 最近运行、私有 CI 账务阻塞、Android/鸿蒙设备延期和本机 Windows UI 验证缺口。
- 只读检查，不修改应用代码、不安装系统组件、不推送、不连接设备。

## Out of scope

- 不重新实现红果接口，不绕过挑战页，不接入账号、Cookie、签名或全剧播放。
- 不把失效的原版截图路径当作像素还原证据。
- 不把 CI 成功推断为 Android 或鸿蒙实机验收。

## Acceptance criteria

- [x] 私有和公开仓库的提交、分支和 allowlist 差异有记录。
- [x] 最近成功的生成模式与普通 push CI run、job 和关键步骤有记录。
- [x] 红果 fixture、测试入口、生产解析器和 live 证据之间的覆盖关系有结论。
- [x] 21 张 golden 均存在，尺寸为 1264×681、1280×720 或 750×404，且 metadata 记录 Flutter revision、字体摘要、run 和哈希。
- [x] Android 双 ABI 与 Windows x64 产物的 manifest 提交和 run 与复审目标一致，哈希核对结果有记录。
- [x] 私有 Actions 账务阻塞、设备延期、本机 Windows UI 工具失败和其他未关闭风险有明确等级。
- [x] 复审结果不把任何未完成的设备或原版像素还原事项写成已完成。

## Evidence commands

- `git status --short --untracked-files=all`
- `git diff --check`
- `gh run view <run> --repo RongleXie/xingyu-theater-public`
- `gh api repos/RongleXie/xingyu-theater-public/actions/runs/<run>/artifacts`
- `node app/tool/check_remote_search.mjs`
- Python JSON、SHA-256、PNG 尺寸和 manifest 核对脚本

## Open questions

无阻塞产品决策。复审只记录证据和剩余风险。
