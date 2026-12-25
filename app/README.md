# 星屿剧场

Flutter 3.50.3，Dart 3.14.3。此目录是工程根目录。发现页默认加载红果综合热播榜，搜索按需加载八榜。红果仅支持官网提供的公开首集试看，其余分集前往官网。选择「本地片库」后记住偏好，Windows 也可用 `xingyu.exe --local` 临时启动本地模式。内置八部演示剧目和三段共用的原创配乐风景样片。个人片库和进度只保存在设备上。进入手机遥控后选择可信局域网地址，使用同网手机扫码，关闭遥控即可撤销会话。

运行 flutter pub get --enforce-lockfile、flutter analyze --no-pub 和 flutter test --no-pub。设备测试运行 flutter test -d DEVICE_ID integration_test/playback_test.dart。完整构建与验收说明见仓库根目录。

Android 验收准备可运行 `python tool/android_acceptance.py`。它只检查源码和构建契约，真实设备安装、横屏焦点、系统媒体控制和红果联网恢复仍需按 `ANDROID_ACCEPTANCE.md` 手工记录。
