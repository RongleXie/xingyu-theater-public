# 星屿剧场 HarmonyOS 发布边界

当前目录保存 HarmonyOS 发布所需的包身份和清单约定。原生媒体实现仍由后续 OHOS 工具链任务提供。公开 CI 使用 tool/verify_platform_manifest.py 验证构建后的 HAP 清单，清单必须列出包名、版本、产物相对路径和 SHA-256。

正式构建输入：

- 包名 studio.xingyu.xingyu
- 平台 ohos
- Release HAP 路径和 SHA-256
- Flutter/Dart 提交、构建号和依赖锁摘要

当前 Flutter 应用在 OHOS 上的能力表由 lib/app_capabilities.dart 提供，未实现的 PiP、投屏、弹幕、后台播放和原生 OHOS 播放器会显示降级原因。
