# 实施

1. 核对 P2 与父任务基线，检查screens.dart、选集组件及 widget 测试。
2. 详情页提取独立选集网格，固定行高按需构建，方向键移动和首尾跳转使目标可见，按剧集 ID 定位。
3. 验证3、79、1000 集，长列表创建少于 100 项，首尾、方向键和滚动可达，记录实际构建数和耗时。
4. 在 app 执行 dart format、flutter analyze --no-pub、flutter test --no-pub，检查交叉影响并记录结果。
