# D · 执行与核验

- [x] 启动前确认本项规划已获审阅，核对当前提交、工作区及依赖。独立开展。只使用隔离测试目录，Windows 原生回归依赖匹配提交的打包产物。
- [x] 先复用隔离测试工具，核实版本与目标路径，运行四组对照。禁用指向真实片库或历史版本的配置。
- [x] 仅修复可证明的应用问题。复测短锁、持续占用和权限恢复，环境限制单列，避免反复重试错误 5。
- [x] 在 app 目录顺序执行下列检查，再按[总计划](../12-15-xingyu-next/implement.md)完成适用的回归。

~~~sh
flutter analyze --no-pub
flutter test --no-pub test/bootstrap_test.dart test/catalog_test.dart test/playback_test.dart test/widget_test.dart
~~~

按 D1、D2 记录环境、预期、实测和未覆盖项。按存储或退出模块单独撤回，不回写临时数据，不改系统权限。
