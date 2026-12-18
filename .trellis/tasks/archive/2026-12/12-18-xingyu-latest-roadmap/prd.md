# 星屿剧场最新迭代计划

## Goal

在 I4/I5 已完成并通过公开 CI 的基础上，规划 I6–I9 后续迭代，优先改善在线发现和遥控体验，再处理视觉可访问性和真实设备验收。

## Current baseline

- I4 已完成 source fingerprint、公开快照检查、release manifest 和 Android/Windows release-pair 校验。
- I5 已完成继续观看、从头播放、owner-scoped 进度清零和相关回归测试。公开 run `50164542042` 的 Ubuntu、Windows、golden 和 release-pair job 全部成功。
- 红果只支持公开结构化数据和首集公开试看，挑战页不绕过，片库不保存媒体 URL。
- 21 张 golden 已建立，公开镜像只保留 allowlist。
- 私有 Actions 仍受账户账务限制。Android、鸿蒙浏览器和本机 Windows 输入仍缺设备证据。

## I6 发现和红果体验

### 目标

让在线发现更易浏览，源站不稳定时仍能理解当前状态。

### 范围

- 显示榜单缓存时间、正在刷新、失败和重试状态。
- 红果详情返回原榜单、搜索词和稳定焦点。
- 统一剧号直查、榜单卡片、搜索结果、详情和首集试看错误状态。
- 继续只展示官网明确列出的分集，不按总集数生成虚构链接。
- 评估本地收藏、追剧、预约与红果条目的统一展示。

### 验收

- 冷启动、缓存命中、刷新失败、单榜重试和全榜搜索都有 widget 回归。
- 详情返回后焦点按稳定剧号恢复，列表顺序改变时不依赖旧索引。
- `HongguoNoPreview`、挑战页、错剧和媒体错配都有清晰的官网返回路径。
- 公开 live 检查继续通过身份、Range、MP4 头和原生首集播放。

## I7 手机遥控增强

### 目标

让手机遥控覆盖电视端常用播放操作，同时保持可信局域网和过期命令保护。

### 范围

- 评估并实现播放进度拖动、快退快进和倍速控制。
- 显示当前分集、播放来源、phase、错误和片库保存状态。
- 改善配对失败、会话过期、断网重连和撤销后的页面恢复。
- 所有新增命令继续绑定 session、generation、episode 和 phase。

### 验收

- remote.dart、lounge_remote.dart、remote_web/index.html 和 remote_test/widget 测试同步更新。
- 旧手机页面不能控制新分集，过期 generation 返回可解释冲突。
- 断网恢复不会重复提交受保护命令，撤销后旧 session 立即失效。
- 远控操作不写入媒体 URL，不扩大局域网监听和来源校验范围。

## I8 视觉和可访问性细节

### 目标

基于已有 golden 处理仍然可见的焦点、滚动、空态和语义问题。

### 范围

- 复核首页、红果加载/失败、详情和无试看状态的焦点路径。
- 重点检查 `750×404` 窄横屏的滚动、文字截断和按钮可达性。
- 统一加载、空态、错误和重试组件的间距、颜色和语义标签。
- 覆盖键盘、方向键、Enter、Escape、屏幕阅读器标签和触控点击。

### 验收

- 每次 golden 更新都有候选图、metadata、哈希和变更理由。
- 三档尺寸 golden 连续两次比较通过。
- 关键按钮具备稳定 ValueKey 和语义标签，焦点不会进入隐藏层。
- 不使用像素容差掩盖未解释的布局变化。

## I9 设备和发布验收

### 目标

补齐真实设备证据，并把设备结果绑定到同一份候选产物。

### 范围

- Android `armeabi-v7a` 和 `arm64-v8a` 安装、启动、播放、暂停、续播、遥控和网络切换。
- 鸿蒙只验收已授权浏览器中的手机遥控，不增加原生 HAP。
- Windows 本机重新区分输入焦点问题和播放器问题，必要时增加不含隐私路径的可观察日志。
- 每次验收记录设备型号、系统版本、ABI、提交、包哈希、网络拓扑和结果。

### 验收

- 设备记录引用 release manifest 和公开 CI run。
- 设备失败能区分应用、系统组件、网络和输入自动化原因。
- 没有设备时保留“未验收”状态，不用 CI 构建替代设备结果。

## 依赖关系

1. I6 可以独立开始，不依赖设备。
2. I7 依赖当前 Playback phase、generation 和 remote session 契约，建议在 I6 稳定后实施。
3. I8 可与 I6/I7 并行，但每次界面改动都必须通过 golden。
4. I9 依赖候选提交、release-pair manifest 和可用设备。
5. 私有账务恢复后，先重跑私有当前 HEAD，再进行正式发布验收。

## Out of scope

- 不绕过红果挑战，不接入 Cookie、账号、签名执行或全剧媒体。
- 不安装 Android SDK、Visual Studio、Flutter 或系统组件。
- 不增加原生鸿蒙工程。
- 不把 golden 解释成原版客户端逐像素证明。
- 不把公开 CI 结果写成 Android、鸿蒙或本机 Windows 实机通过。

## Release gates

- I6/I7 每批必须有对应单元或 widget 回归和公开 CI 记录。
- I8 每次 golden 更新必须保留 actual、expected、diff 和 metadata。
- I9 只允许发布带同一 commit、run、source fingerprint 和 lockfile 摘要的产物。
- 双仓同步后必须运行 public snapshot check 和 mirror verifier。

## Open questions

无阻塞规划问题。I6–I9 每批实施前再确认具体 UX 取舍和设备可用性。
