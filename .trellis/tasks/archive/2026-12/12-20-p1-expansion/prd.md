# P1 内容与终端扩展

## Goal

补齐受限站源、多线路分季、预加载后台播放和手机平板电视适配

## Requirements

- 提供受限、可测试的站源接口，至少保留红果并加入一个公开的第二站源。
- 在线详情支持多线路、分季、集数变化和续播预加载。
- 播放支持后台音频、系统媒体控制和在现有设备上的清晰度/线路选择。
- 发现页支持通用推荐、分类、榜单和搜索结果模型，同时保留红果专用状态。
- 增加手机、平板和 Android TV 的布局与焦点验收。

## Acceptance Criteria

- [x] 第二站源可在离线 fixture 中加载列表、详情和至少一集媒体。
- [x] 多线路或分季失败时保留当前可播放内容并给出重试入口。
- [x] 后台切换和系统媒体命令不会丢失进度或重复创建播放器。
- [x] Android 和 Windows 将活动播放会话提供给系统媒体控件，并在应用进入后台后继续当前播放。应用进入后台后才完成的加载不会自动开始播放。其他平台明确显示不支持。
- [x] 三档尺寸 golden 和 TV 焦点测试通过。

## Dependencies

- 依赖 P0 的稳定内容模型、媒体计划和下载/片库接口。

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
