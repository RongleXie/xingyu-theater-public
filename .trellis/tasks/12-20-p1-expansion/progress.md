# P1 implementation progress

日期：2026-12-20

已实现第一切片：

- 新增 SourceAdapter、SourceCapabilities 和 FixtureSourceAdapter，用离线 fixture 验证第二站源列表、详情和媒体解析。
- 在线剧目模型支持 PlayLine、DramaSeason、source/season 元数据。
- Playback 支持注入 MediaResolver，将媒体 headers 传入 video_player 网络后端。
- 增加 preload 和系统播放命令映射，带 generation 生命周期保护。
- 保留现有红果和 Blender 解析路径，旧构造器参数继续兼容。
- 新增 source adapter 测试。

已运行：

- dart format --output=none --set-exit-if-changed，通过。
- git diff --check，通过。
- Trellis implement.jsonl 和 check.jsonl 校验通过。

环境限制：

- 当前环境没有 Flutter CLI，完整 Flutter analyze、widget tests、golden 和 Windows 播放检查需在公开 CI 验证。
- 分季/多线路数据契约已落地，详情页切换控件和手机/平板/TV golden 仍是 P1 后续切片。
