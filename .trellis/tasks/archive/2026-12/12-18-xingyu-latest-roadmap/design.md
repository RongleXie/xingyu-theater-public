# 技术设计

## 边界

I6 使用 HongguoFeed、HongguoPanel、discover 和搜索返回状态。I7 使用 RemoteServer、lounge_remote、remote_web 和对应测试。I8 使用现有 Lounge 状态组件和 golden 测试。I9 只消费候选 artifact 与设备记录，不扩大应用边界。

## 数据和状态

- 在线卡片使用 series ID，分集使用 episode ID。
- 播放命令使用 generation、phase 和 session。
- 缓存只保存公开卡片摘要和允许的海报，不保存解析媒体 URL。
- 设备证据必须记录 release manifest 的 commit、run、source fingerprint、lockfile 摘要和包哈希。

## 回滚

I6、I7、I8 分开提交。I9 是验收资料，不改产品行为。任一体验批次失败可独立回滚。
