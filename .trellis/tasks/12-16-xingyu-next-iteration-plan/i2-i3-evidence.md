# I2/I3 实施与公开 CI 证据

## 代码提交

- I3 播放器与遥控交互：0292315
- I2 红果首页视觉状态：ee98a52
- CI 兼容修正：91778d7、d504ccf、924edb3、f22041a、5878fe9

## I3 已完成

- 运行中片库格式异常统一显示恢复提示。
- 倍速等待支持电视端和手机遥控取消，迟到 native 回调不会恢复播放。
- 长拖动开始时暂停控件隐藏计时，结束后恢复计时。
- 倍速提示出现时主动唤醒播放器控件。
- 遥控状态同步 speedPending 和 speedNotice，加入 cancelSpeed 操作，并按操作代次隔离超过响应窗口的旧命令。

## I2 已完成

- 红果首页加载态加入进度指示和稳定 ValueKey。
- 红果榜单失败、缓存刷新和重试状态使用统一可见提示容器。
- 新增冷启动加载/失败状态和运行中片库损坏提示回归。
- 保留首页几何、焦点恢复、ValueKey、红果默认入口和遥控协议。

## 公开 CI

公开镜像运行 49838382938，提交 f73b0fd44fd7fab229496814f95a89544d8e0e94。

- Ubuntu 通过 Flutter revision、Dart format、Flutter analyze、全部离线测试、遥控搜索检查和 Android ARM32/ARM64 构建。
- Windows 通过 Flutter revision、Windows x64 release、Windows player exercise。
- 该次运行成功，结论为 success。

## 尚未闭环

- 私有仓库 Actions 仍因账户配额/预算在 job step 前拒绝，尚未对私有 HEAD 5878fe9 获得独立 CI 证据。
- 红果 live 运行 49801473562 的详情解析失败。当前官网详情响应为空壳和脚本页面，结构化详情与首集试看检查暂不能通过。
- Android 和鸿蒙实机尚未验证。
