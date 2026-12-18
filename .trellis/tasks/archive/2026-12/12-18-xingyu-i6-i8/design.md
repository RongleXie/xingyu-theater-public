# I6–I8 技术设计

## 边界

I6 使用 HongguoFeed、HongguoPanel、HongguoHome、discover 和搜索状态。I7 使用 RemoteServer、lounge_remote、remote_web 和对应测试。I8 使用 Lounge 状态组件、Semantics、FocusScope 和 visual golden。

## 核心契约

- 红果卡片和详情用稳定 series ID，分集用 episode ID。
- 异步刷新、详情 lookup 和返回焦点使用 generation 或稳定 ID，不能依赖旧索引。
- 手机命令绑定 session、generation、episode 和 phase，错误不重复提交。
- golden 固定 renderer、字体、尺寸和确定性 fixture。

## 回滚

I6、I7、I8 分开提交。I6/I7 行为失败可独立回滚，I8 基准变化必须保留 actual/expected/diff。
