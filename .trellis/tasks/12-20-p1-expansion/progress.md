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
