# 执行顺序与验证

父任务负责整体验收。批准规划后从 A 子任务开始，按独立交付项推进。启动前核实参考图、任务依赖、测试环境与工作区状态。

1. A 先交首页同尺寸对照表和导航回归。旧基准已满足的项目不重复修改。
2. B 沿用 A 的规则打通搜索与分类两条观看路径。C 的来源测试可先行，涉及详情的部分和 B 联验。
3. D 可独立复现。若发现正常应用目录也会丢失进度，立即提前处理并暂停候选包推荐。
4. E 汇总同一提交的结果。取得全剧授权或恢复实机验证后再开对应后续项。

## 验证命令

仅使用已有 Flutter 环境，在 app 目录串行执行。依赖缺失时先执行 flutter pub get --enforce-lockfile。

~~~sh
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
~~~

涉及在线来源时分别记录以下实时检查。

~~~sh
flutter test --no-pub tool/live_source_test.dart
flutter test --no-pub tool/live_hongguo_test.dart
~~~

私有 Build theater 工作流启用 live 后，核对 Linux 的 bash tool/check_apks.sh、Windows 的 python tool/check_release.py 与 flutter test --no-pub -d windows integration_test/stream_test.dart。失败记录首次原因和复跑差异。没有实际执行的项目不得标为通过。

## 停止条件

每个子项按本项验收条件记录证据。重点复核 discover.dart 焦点、播放切换、catalog.dart 写入和原生关窗。发生丢数据、越权播放、构建失败或关键导航无法返回时，停止推荐该包，按子项设计回退并复测。
