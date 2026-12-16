# 实施

1. 核对 P5 与父任务基线，检查main.dart、discover.dart 及相关 part。
2. 按现有 Dart part 组织页面和遥控适配，保留状态所有权及销毁顺序。
3. 验证重构前后相同播放、遥控及页面测试通过，协议保持兼容。
4. 在 app 执行 dart format、flutter analyze --no-pub、flutter test --no-pub，检查交叉影响并记录结果。
