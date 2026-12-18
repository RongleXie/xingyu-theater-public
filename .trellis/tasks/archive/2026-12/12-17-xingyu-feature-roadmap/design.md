# 技术设计

## 边界

迭代继续沿用 `Catalog`、`Library`、`Playback`、`HongguoFeed`、`HongguoSource`、`RemoteServer` 和 `Lounge` 的现有边界。新增行为优先通过现有状态模型、稳定 episode ID、generation、phase 和统一错误分类实现。

## 批次关系

- I4 只改 CI 和交付资料，确认双仓快照与产物证据规则。
- I5 修改 Playback、Library 和 Lounge 的播放恢复入口，先补状态和存储契约测试。
- I6 修改 HongguoFeed、HongguoPanel、discover 和搜索返回路径，保留公开数据限制。
- I7 修改 remote.dart、remote_web、lounge_remote.dart 和相关 widget 测试，协议字段必须向后兼容。
- I8 修改共享 UI 状态和 golden 测试，所有图片更新必须有候选、metadata 和理由。
- I9 不改变产品代码边界，使用候选提交、manifest 和设备记录完成验收。

## 关键契约

- 片库永远只保存稳定 ID、偏好、进度和必要缓存，不保存解析出的媒体地址。
- 迟到异步结果必须通过 generation、session owner 或当前请求标识丢弃。
- 红果只读取官网公开结构化数据和首集公开试看，不处理 Cookie、签名或挑战绕过。
- 手机命令必须绑定当前 session、generation、episode 和 phase，过期命令返回可解释错误。
- 设备验收必须引用同一提交的 manifest 和包哈希。

## 回滚

I4–I8 分批提交。任何用户体验批次失败时可独立回滚。设备验收和发布证据不修改应用行为。
