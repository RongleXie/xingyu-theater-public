# 星屿剧场完整复审报告

复审时间为 2026-12-17，目标为私有源 `main` 和公开 staging checkout `main`。本轮没有修改应用代码，没有安装组件，没有连接设备，也没有推送复审任务文件。复审时私有远端 `main` 为 `2113d3d`，稍后的本地 task archive 与 journal 提交没有推送。

## 结论摘要

前四批的公开 CI 证据仍然可复现，公开仓库边界符合 allowlist，红果 captured fixtures 和视觉基准均存在。最新公开普通 push run `50027427259` 全绿，但它对应公开提交 `3994ac52`，属于基准图提交时的交付候选。私有源当前提交为 `2113d3d`，私有 CI 仍被账户账务阻断，因此没有当前私有 HEAD 的完整构建证据。

## 已核对证据

### 双仓边界

- 私有应用与 workflow allowlist 共 145 个文件，公开对应范围共 144 个文件。唯一私有独有文件是 `app/tool/render_local_test.dart`。
- 公开树没有 `.trellis`、`.codex`、`.agents`、`.toolchain`、`dist`、缓存、密钥或报告路径。
- 公开 staging checkout 工作树干净。私有工作区存在未跟踪的 Trellis、Codex、spec 和分析文件，它们未纳入公开快照。
- 私有 `.github/workflows/build.yml` 相较公开快照多一个 `Detect committed visual baselines` 步骤。公开仓库当前有 21 张 PNG，所以现有普通 push 仍执行 golden 比较并已通过。差异只会影响无基准文件时的比较门控，属于低风险的双仓 workflow 漂移。

### CI

- 生成模式 run `50023528514` 对公开提交 `2b2394d` 成功。Ubuntu 和 Windows 均通过格式、analyze、golden 生成、离线测试、重复比较、Android、Windows 和 live 步骤。
- 普通 push run `50027427259` 对公开提交 `3994ac52` 成功。Ubuntu 和 Windows 两个 job 的格式、analyze、离线测试、golden 比较、Android 双 ABI、Windows Release 和 Windows 播放器步骤均通过。
- 早期失败 run 的原因已被修正并保留在 Actions 历史中，主要包括测试格式、冗余 import、模拟 HTTP 请求头重复定义和基准图尚未提交。
- 私有 workflow `50027321424` 的 Linux、Windows 两个 job 均为零 steps，失败发生在 job 开始前。私有 run annotations 查询返回 404，较早的 `49980690624` annotations 明确提示账户付款失败或支出限制。现有证据支持这是环境账务阻断，而非源码失败。

### 红果

- 生产 `HongguoSource` 保留剧号、剧名、首集 URL、VideoObject 身份和同源公开 MP4 校验。
- 两份最小 fixture 分别覆盖 `TVSeason` 和 `TVSeries`。回归测试覆盖显式分集排序、跨剧首集、跨剧媒体、试看撤回、挑战页、进度落盘和禁止保存媒体 URL。
- fixture README 明确没有 Cookie、账号、签名执行、整页脚本、媒体字节和挑战绕过。
- 公开 live CI 已验证榜单、首集 Range、MP4 文件头、原生播放、暂停和续播。

### 视觉基准

- `app/test/goldens/` 存在 21 张 PNG，覆盖本地首页、红果首页、加载、失败、本地详情、红果详情和无试看详情。
- 所有图片尺寸属于 1264×681、1280×720、750×404。
- 生成 metadata 记录 Flutter revision `493b58a7f990b9f69491a0116208c713946ece77`、字体摘要、lockfile 摘要、run 和 21 个 PNG 哈希。metadata 的 `formatting`、`analyze`、`generation`、`offline`、`repeat` 均为 `success`。
- 当前工作树 PNG 哈希与生成 metadata 完全一致。两个独立生成 run 的同名图片此前已逐文件确认相同。
- 视觉基准证明当前版本回归稳定，不证明与已失效的原版截图逐像素一致。

### 发布产物

- run `50027427259` Android manifest 对应 commit `3994ac52` 和 run `50027427259`，包含 armeabi-v7a 与 arm64-v8a 两个 APK。两个 APK ZIP 完整，ABI 目录正确。
- 同一 run Windows manifest 对应相同 commit 和 run，包含 x64 EXE、Flutter DLL、插件 DLL、资源和 32 个文件摘要。
- Android verification 报告显示两个包各一个 signer，证书摘要一致。
- 两份 manifest 的 lockfile SHA-256 看起来不同。Android 值 `a58ab1…` 匹配 Git LF blob，Windows 值 `fe0ae3…` 精确匹配同一 lockfile 的 CRLF 形式。差异来自两个 runner 的检出换行，不表示依赖锁内容不同。
- 这些 manifest 是候选提交 `3994ac52` 的证据，不代表私有源最新 bookkeeping 提交 `2113d3d` 已重新构建。

## 风险和未完成项

| 等级 | 风险 | 证据和处理 |
| --- | --- | --- |
| 高 | 私有 Actions 仍无法启动 | 当前私有 run `50027321424` 两个 job 都是零 steps，旧 run `49980690624` annotations 指向付款失败或 spending limit。需要账户侧恢复后重跑私有 HEAD。 |
| 中 | Android 和鸿蒙没有实机验收 | 本轮只有 CI 构建和 Windows/公开 live 证据。不能把 CI 当作设备通过。 |
| 中 | 本机 Windows 进度验证未归因 | 隔离发布包启动后 Enter 没有产生进度 owner，Computer Use 通道不可用，无法区分焦点输入失败和播放器失败。 |
| 中 | 发布 manifest 对应候选提交 | 最终普通 push manifest 对应 `3994ac52`，私有源后来有任务和日志 bookkeeping 提交。应用代码未变，但如需最新提交发布证明应重新跑候选构建。 |
| 低 | 原版截图不可用 | 当前 golden 是回归基准，不能支持原版像素还原结论。 |
| 低 | 工作区有大量未跟踪 Trellis/Codex 文件 | 它们不在公开 allowlist。提交前仍需避免误加到私有应用提交。 |
| 低 | 私有与公开 workflow 有首次基准检测步骤差异 | 公开仓库已有基准，所以当前 CI 不受影响。后续同步 workflow 时应统一该条件，避免删除基准后两仓表现不同。 |

## 复审判定

- [x] 私有与公开 allowlist 差异已记录。
- [x] 公开成功生成模式和普通 push run 已记录。
- [x] 红果 fixture、测试和 live 证据关系已核对。
- [x] 21 张 golden 的数量、尺寸、哈希和 metadata 已核对。
- [x] Android 与 Windows manifest 的提交、run 和文件摘要已核对。
- [x] 私有账务、设备延期、Windows UI 未归因和原版截图限制已分级记录。
- [x] 复审没有把设备验收或原版像素一致写成已完成。

## 本地只读命令

`git diff --check`、公开远程搜索检查、PNG 尺寸和 SHA-256、manifest JSON、APK ZIP 和公开 allowlist 检查均完成。Flutter/Dart 运行时验证沿用公开 CI，本机没有安装 SDK。
