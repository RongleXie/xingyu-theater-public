# 执行
1. 核实榜单映射、模型空值和返回栈约束，补充来源、链接、分集边界测试，修改来源层。
2. 连接面板、更新组件测试与 README，检查窄屏及电视端。主要风险为迟到请求、加载过多封面、空集进入播放器。
3. 在 app 执行 dart format --output=none --set-exit-if-changed lib test integration_test、flutter analyze --no-pub、flutter test --no-pub、flutter test --no-pub tool/live_hongguo_test.dart。以 [live] 提交到已授权私有仓库，由 CI 验证 Windows 联网与 Android、Windows 构建，下载检查摘要。故障时保留上一版 dist/34b2814。
