# B · 执行与核验

- [x] 启动前确认本项规划已获审阅，核对当前提交、工作区及依赖。沿用 A 的视觉规则。可先复现导航问题，视觉合并在 A 后。
- [x] 记录搜索与分类两条完整按键序列，先补回归用例再修复有证据的断点。
- [x] 验证退出、重试、空结果及列表变化，按页面留存本地截图。缺图页面仅验收一致性和可操作性。
- [x] 在 app 目录顺序执行下列检查，再按[总计划](../12-15-xingyu-next/implement.md)完成适用的回归。

~~~sh
flutter analyze --no-pub
flutter test --no-pub test/widget_test.dart test/episode_grid_test.dart test/remote_test.dart test/playback_test.dart
~~~

按 B1、B2 记录环境、预期、实测和未覆盖项。按页面回退焦点逻辑，不改片库结构。
