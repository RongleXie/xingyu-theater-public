# Android 验收清单

`python tool/android_acceptance.py` 检查源码中可以由 CI 证明的 Android 契约，并输出 JSON 报告。公开 CI 还会构建 armeabi-v7a 与 arm64-v8a split APK，再运行 `tool/check_apks.sh`。

## CI 可证明

- 包名为 `studio.xingyu.xingyu`，最低 SDK 为 24。
- Activity 默认横屏，应用保留互联网权限。
- 媒体会话使用 `mediaPlayback` 前台服务类型。
- 未声明投屏功能时移除 connected device 与 Wi-Fi 权限。
- catalog、远控网页和字体媒体资源仍在 Flutter 资产清单中。
- release signing 仍由 `XINGYU_RELEASE_SIGNING_REQUIRED` 和 GitHub Secrets 控制。
- Android split APK 构建和 ABI ELF 检查通过后，产物可交给设备验收。

## 真机待办

以下项目不能由静态检查或公开 CI 代替，必须在真实 Android 设备上记录设备型号、系统版本、架构和结果。

- 安装并启动 APK，确认首次启动进入红果发现页。
- 验证横屏焦点、返回、搜索、详情和首集试看。
- 验证系统媒体控制、后台播放、暂停、续播和退出清理。
- 在真实网络下验证红果超时、线路失败、重试恢复和遥控端配对。
- 若使用正式签名，核对证书摘要与发布清单。

Android 真机尚未在当前环境执行。此清单不把 CI 构建结果表述为设备验收结果。
