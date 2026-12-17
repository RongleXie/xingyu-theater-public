# 星屿剧场后续迭代规划

## 目标

在前三批应用迭代稳定的基础上，完成私有 CI 恢复、红果详情兼容、跨平台验收和视觉证据建设，并保持私有源仓库与公开镜像边界清晰。

## 当前基线

- 2026-12-17 核查时，私有本地 main、origin/main 和 GitHub main 均为 `d277138`。应用生产代码没有未提交修改，工作区仍有本轮测试、工作流资料和分析文件。
- 公开镜像已有非 live workflow `49980850463` 和 live workflow `49988446205` 成功记录，新增代码的 R3 生成模式 workflow `50023528514` 在 Windows 和 Ubuntu 均成功，覆盖红果、Blender、原生 HTTPS 续播、格式、分析、全离线测试、Android 双 ABI 构建、golden 生成与两次像素比较。该 run 对应公开提交 `2b2394d`。
- 核对两仓 Git blob 后，私有 `app/` 与 `.github/workflows/` 共 112 个文件，公开对应范围共 111 个文件，唯一差异是公开快照排除本地截图工具 `app/tool/render_local_test.dart`。
- 私有最新 workflow `49980690624` 使用 `6a333df`，Linux 和 Windows job 均无 steps。两条 check annotation 均提示近期账户付款失败或支出上限需要提高。当前 HEAD 没有独立的私有完整 CI 成功记录，不能将该失败归为应用测试失败。
- 红果榜单和搜索已有接入。早先详情研究记录为反爬挑战页，`f2fd0e3` 已增加挑战分类。2026-12-17 14 时的只读复查使用现有应用请求头，两部剧恢复结构化详情与同剧首集媒体，HTTP Range、4096 字节和 MP4 文件头均通过。结果及最小字段 fixture 已写入 `research/`，该 Python 探测不替代应用 Dart 解析与原生播放验收。
- Android、鸿蒙没有实机验收记录。
- I2 有布局和状态测试。本轮固定 renderer 的视觉 golden 已生成并审阅，21 张 PNG 分别覆盖 7 种状态与 3 种尺寸。

## 阶段验收状态

- I1、I2、I3 的应用修复已有非 live 公开 CI 证据，I4 发布和设备验收仍未完成。
- R0 部分完成。并发取消旧运行已生效，公开产物 `android-internal` 和 `windows-x64` 均存在且未过期，私有 CI 仍受账户账务或支出限制阻断。
- R1 部分完成。已实现反爬挑战分类，本轮两个公开样本的详情、首集身份和 HTTP Range 探测成功。公开 live workflow `49988446205` 的第二次尝试已成功，覆盖红果榜单、首集媒体、原生试看和续播，源站历史间歇挑战仍保留离线回归。
- R2 的 CI 发布验收已完成。Android 实机、鸿蒙浏览器遥控和本机 Windows 自动输入仍未验收，属于已明确延期的设备工作。
- R3 已生成并人工审阅 21 张固定 renderer golden。两个独立 CI 生成 run 的每张图片 SHA-256 完全相同，生成 run 的离线测试和 golden 重复比较均通过。图片已复制到私有与公开工作树，普通 push run `50027427259` 已再次通过基准比较、格式、analyze、完整离线测试、Android 双 ABI、Windows 发布包和播放器检查。它们建立当前版本回归基准，不证明与已失效原版截图逐像素一致。
- 用户早先提供的原版截图临时路径当前已失效。历史几何对照记录仍存在，建立当前版本 golden 可以验证后续视觉回归，原版像素还原度需要有效参考图才能重新评估。
- 本轮 `git diff --check`、Python 元数据语法检查和 `node app/tool/check_remote_search.mjs` 通过。公开 workflow `50023528514` 的格式、analyze、完整离线测试、golden 生成、重复 golden 比较、Android 和 Windows/live 检查均通过。本机没有 Flutter/Dart，不运行本地 SDK 检查。

## 迭代批次

### R0 CI 恢复和仓库卫生

恢复 Actions 额度或预算，重跑私有当前 HEAD 的完整 workflow。清点并归档已结束 Trellis 任务，复核公开镜像 allowlist、敏感信息、临时工具和分析资料边界。

完成条件是私有 job 真正进入 steps，私有和公开 SHA、workflow、产物清单有记录。

### R1 红果详情兼容研究

复核恢复响应的官网结构化详情与首集媒体，优先验证现有解析器。保存 `TVSeries`、`TVSeason` 及历史挑战页的最小字段 fixture，保留严格剧号、剧名、集号、媒体主机和首集试看校验。官网列出的集数会变化，只展示响应明确列出的有效条目。

后续若再次只有反爬挑战页，保留 `HongguoChallenge` 分类，不通过 Cookie、签名计算或浏览器自动化绕过。单次恢复不作为上游持续可用的保证。

完成条件是离线 fixture 和 live 检查都能验证至少一部详情、首集和 HTTP Range，并保持片库不保存媒体地址。

### R2 I4 发布和设备验收

在 R0 和 R1 通过后，以同一提交运行 Linux、Android ARM32/ARM64、Windows x64 和 Windows 播放器检查。下载产物，核对 release manifest、SHA-256 和源码提交。

获得设备后验收 Android 播放、续播、遥控和 Windows 发布包。获得鸿蒙设备后只验收浏览器遥控，原生鸿蒙播放器另行规划。

完成条件是设备记录包含型号、系统、ABI、包哈希、网络拓扑和结果。

### R3 视觉 golden

使用现有公开 CI 的固定 Flutter renderer，固定字体、窗口尺寸和确定性数据，建立首页 `1264×681` golden，再扩展 `1280×720`、窄横屏和详情页关键状态。

完成条件是固定环境下 golden 连续两次比较通过，首页、详情和关键状态都有基准图，图片来源、Flutter revision、字体摘要和更新理由可追溯。差异必须保留 actual、expected 与 diff 图片。

### R4 维护和发布节奏

私有仓库继续唯一源仓库，公开仓库只接收清理快照。普通 push 运行格式、分析、离线测试和轻量构建。Windows、Android 产物和 live 检查在候选提交或手动 workflow 运行。保留并发取消旧运行。

## 依赖顺序

1. R0 先恢复验证能力和仓库边界。
2. R1 可在等待 R0 时用 fixture 研究，但不能绕过反爬挑战。
3. R2 依赖 R0 和 R1。
4. R3 不阻塞内部测试，但阻塞像素级还原声明。
5. R4 持续执行，贯穿所有批次。

## 约束

- 不安装 Android SDK、Visual Studio 或其他系统组件。
- 不连接未授权鸿蒙远程地址。
- 不扩大红果授权范围，不接入账号或全剧播放。
- 不把 Trellis、Codex、代理配置、临时脚本、缓存、报告、产物或密钥同步到公开镜像。
- 所有片库和播放异常测试使用临时目录、合成文件或公开页面 fixture。

## 总体验收

- 私有当前 HEAD 有完整 CI 证据，账户阻断与代码失败可区分。
- 红果详情兼容有 fixture 和 live 证据，或者有明确、可审计的源站阻断报告。
- Android、Windows 和获授权的鸿蒙浏览器有设备验收记录。
- 首页和详情的像素级声明有 golden 证据。
- 双仓维护边界和 Actions 消耗策略有持续记录。

