# 遥控搜索与在线片单刷新 · 实施顺序

1. 用内置目录和网页建立 Node 回归，先验证旧版两项漏搜，再核对修复后全部命中。接入已有 CI 或已有测试入口。
2. 用可控目录响应和模拟手机选集在 online_widget_test.dart 覆盖首次加载和两次返回。修改 online_panel.dart 并保留现有保护。
3. 在 app 检查网页脚本，并运行 flutter test --no-pub test/online_widget_test.dart test/remote_test.dart test/viewing_path_test.dart。核对发行包包含新网页。
