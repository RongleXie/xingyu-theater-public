# 执行计划

1. I6 先补缓存状态、详情返回、直查和错态测试，再改发现交互。
2. I7 先扩充协议和网页状态机测试，再实现进度/倍速命令。
3. I8 按状态和尺寸逐项修改并更新 golden。
4. I9 在私有账务恢复或可用公开候选上执行设备矩阵。

每批验证：

- `git diff --check`
- `node app/tool/check_remote_search.mjs`
- Dart format、Flutter analyze、Flutter test
- 对应 public CI 普通 push 和必要时的 live workflow
- 双仓 snapshot/mirror 检查
- golden、manifest 或设备记录

本轮只完成规划。实施前需要用户批准最终计划。
