# P7 发布与内容验收

2026-12-14 · b66c136 / 5ade85c

锁定工具链，Windows 增加片库测试，双 APK 检查版本码与签名证书一致性。清单记录提交、运行、锁文件和产物摘要。用旧版包验证两端均拒绝错误网页，使用对应 checkout 换行恢复夹具后通过。首次运行 49191362284 的 Android 成功，Windows Release 有 5、10 秒检查点，但重挂后进度回退，已修复。正式签名、商业内容和设备验收保留待验。

本地验证使用 Flutter 3.50.3 和 Dart 3.14.3。17 个文件格式通过，静态分析零问题，完整测试 52 项通过。记录见 .toolchain/final-suite.log。

本次实施已验收。提交 5ade85c 的双端 CI 49193042167 通过。详见 dist/5ade85c/验收报告.md。

## 2026-12-14 内测验收

[Actions 49193042167](https://github.com/RongleXie/xingyu-theater/actions/runs/49193042167) 对应 main 提交 5ade85c3304a20020b1956e183e586b9958ea99b。Ubuntu 24.04 和 Windows Server 2022 两项均成功。源码改动见 b66c136 和 5ade85c。构建、复核和对照文件仅保存在本地 dist，CI 产物在私有库中。

- Flutter 3.50.3 和 Dart 3.14.3。依赖锁校验成功，17 个文件格式检查通过，静态分析无问题。本机 Windows 52 项通过。Ubuntu 51 项通过，跳过仅限 Windows 的隔离区并发测试。Windows 的 18 项片库测试包含该项。
- Windows Server 2022 x64 的 Release 通过键盘进入播放，写入第 5 和第 10 秒两个递增检查点。Debug 原生集成测试使用 WARP，依次打开 dawn、dusk、dawn。暂停、快进、恢复、换集、重新加载和两次退出后的 6–9 秒断言通过。此前运行 49191362284 第二次退出时为 5 秒，未降低原有验收标准。
- Android 包名 studio.xingyu.xingyu，版本 1.0.0，最低 API 24，目标 API 36。ARM32 和 ARM64 版本码分别为 1001 和 2001。CI 使用 aapt 和 apksigner 验证，两包都通过 v2 验签且只有同一个 Android Debug 签名者。换一次构建可能更换证书，不能保证跨构建覆盖安装。
- 下载后按 release-manifest.json 复核两份 APK、31 个 Windows 文件、提交和运行编号。两端各核对 13 项内容资源，涵盖片库、海报、媒体及遥控页。文本仅在本地比对时统一换行，CI 逐字节比对对应检出。Windows 主程序、Flutter 及视频插件的 PE 头均为 x64。

| 内测文件 | SHA-256 |
|---|---|
| android-internal/app-armeabi-v7a-release.apk | `f9eb9e9b08ab1d87c675ee14a016da0937c4444ae32f932ca447613e10109e5c` |
| android-internal/app-arm64-v8a-release.apk | `5fb13e86801c1cc674b8f2ee2961ecc80b89be5e18c88d58c2fb696d0280b31b` |
| windows-x64/xingyu.exe | `0472f5849484a7f6fd6f3c13670adbb3fa7849baef107db5f4a3b7eec5d585d0` |

两份 APK 证书的 SHA-256 为 `4a8fe0a7132916ac7c308aef20b20d78156214158f9c9c566a77073d832ffd8f`。

## 设备与发布边界

本轮完成七个优化子任务。父任务 AC4 和 AC5 中的实机项仍待验。未安装系统组件，未连接鸿蒙地址。

| 项目 | 当前证据 | 后续验收条件 |
|---|---|---|
| Android | 两 ABI 构建和验签通过，用户暂缓实机验证 | 分别记录目标型号、系统和 ABI，实测启动、方向键、播放、暂停、跳转、切集、续播和错误恢复 |
| HarmonyOS | 工程无 HAP，设备版本、运行时和浏览器能力未知 | 区分手机浏览器遥控和客户端运行，先确认系统版本、支持包格式与运行时 |
| 手机与电视 | Windows NT 10.0.19045 上 Chrome 158.0.8127.109，390×844 触控模拟，Dart IPv4 回环服务，播放回调模拟 | 记录两端型号、系统、浏览器和客户端版本、同网拓扑，验证扫码、状态同步、播放、失效、撤销及断线重连 |
| 正式发布 | 使用演示片段与内测签名 | 独立管理正式签名，先核对内容、区域、期限和海报字幕授权，再按 README 的内容服务方案验收 |

升级前建议备份旧片库。首次成功写入后旧版客户端无法直接读取 schema 2。Windows 需保留完整目录，CI 播放结果仅覆盖该测试环境。
