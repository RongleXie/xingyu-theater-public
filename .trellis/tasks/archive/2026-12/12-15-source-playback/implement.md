# C · 执行与核验

- [x] 启动前确认本项规划已获审阅，核对当前提交、工作区及依赖。可独立验证目录及播放，涉及详情的交互与 B 合并复测。
- [x] 列出现有测试覆盖，补缺失的状态、重试和快速切换用例，确认失效响应不会覆盖新选集。
- [x] 在适配器和面板层处理已复现问题，运行两项实时目录检查及 CI Windows 原生播放。分别记录每个来源的结果。
- [x] 在 app 目录顺序执行下列检查，再按[总计划](../12-15-xingyu-next/implement.md)完成适用的回归。

~~~sh
flutter analyze --no-pub
flutter test --no-pub test/online_test.dart test/online_widget_test.dart test/hongguo_test.dart test/hongguo_widget_test.dart test/playback_test.dart
~~~

按 C1、C2 记录环境、预期、实测和未覆盖项。按来源撤回变更，保留离线入口与来源署名。
