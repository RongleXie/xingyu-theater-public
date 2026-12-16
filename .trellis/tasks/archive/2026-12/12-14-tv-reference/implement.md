# 实施

1. 核对 P3 与父任务基线，检查discover.dart 和 widget 测试。
2. 在 discover.dart 对比横幅亮度、右侧焦点构图和缩放比例，保留当前六列几何。
3. 验证横幅左上角 60.5、121，尺寸 1143×246，卡片顶部约 433，焦点与按钮边界有测试和同尺寸渲染。
4. 在 app 执行 dart format、flutter analyze --no-pub、flutter test --no-pub，检查交叉影响并记录结果。
