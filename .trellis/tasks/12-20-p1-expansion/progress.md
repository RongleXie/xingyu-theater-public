# P1 implementation progress

日期：2026-12-20

已实现第一切片：

- 新增 SourceAdapter、SourceCapabilities 和 SourceAdapterResolver。生产界面复用 Blender 公共片库适配器，离线 fixture 只保留在测试支持目录。
- 在线剧目模型支持 PlayLine、DramaSeason、source/season 元数据。
- 详情页可切换具备集数数据的分季和线路。切线会先初始化新后端，失败时保留当前播放器。
- Playback 支持注入 MediaResolver，将媒体 headers 传入 video_player 网络后端，并缓存初始化后的下一集后端。
- 增加 preload 和系统播放命令映射，带 generation 生命周期保护。
- 线路和分季控件已接入详情页，站源解析器统一处理红果和第二站源的线路选择。
- 保留现有红果和 Blender 解析路径，旧构造器参数继续兼容。
- 新增 source adapter 测试。

已运行：

- dart format --output=none --set-exit-if-changed，通过。
- git diff --check，通过。
- Trellis implement.jsonl 和 check.jsonl 校验通过。

环境限制：

- 当前环境没有 Flutter CLI，完整 Flutter analyze、widget tests、golden 和 Windows 播放检查需在公开 CI 验证。
- 手机/平板/TV 的专门布局、焦点和 golden 仍需在 CI 复核。当前 Flutter SDK 缺失，无法本地运行 Flutter 测试。

## 2026-12-21 系统媒体与后台播放补齐

- Windows 与 Android 接入系统媒体会话，节目元数据和播放状态与共享 Playback 同步。系统播放、暂停、停止、快退、快进、定位、上一集和下一集操作回到同一个 Playback。
- Android 前台服务限定为 mediaPlayback，移除当前未实现投屏所需的 connected-device 与 Wi-Fi 权限。保留后台音频需要的 wake lock。
- 已播放内容在应用隐藏后继续播放。切集加载在后台结束时不自动播放。尚未开始播放时的系统播放命令仍可启动当前剧集。
- 新增后台生命周期、系统命令、进度定位和系统会话关闭测试。Dart 格式通过。Flutter 测试、完整分析与 Android/Windows 构建待公开 CI 验证。
- Trellis 全范围代码复核未发现阻塞性源码或插件 API 问题。剩余验证依赖公开 CI。
- P1 使用锁定的 flutter_media_session 3.3.1，包含 Android 12+ 媒体按键路由和 Windows 播放状态修复。Android 首次启用时系统可能请求通知权限。
- Android 焦点仍由 video_player_android/ExoPlayer 处理，避免第二套媒体会话焦点逻辑重复暂停和恢复。
