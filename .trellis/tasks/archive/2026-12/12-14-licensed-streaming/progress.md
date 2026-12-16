# 星屿剧场 1.0.0 联网版验收记录

2026 年 12 月 14 日，私有仓库 RongleXie/xingyu-theater 的 main 分支提交 34b2814288c551b55790d001cc5b0b826cb3899e。GitHub Actions 运行 49266952080 的 Android 与 Windows 任务均成功。联网播放在 Windows CI 验证，Android 仅完成构建和包检查。

## 使用入口与内容范围

首页「热门剧」旁有两个入口，原有离线片库可独立运行。

- 「在线片库」按需读取 Blender Open Movies。当天官方频道返回 23 条记录，7 部公开影片标注 Attribution。可按片名、合集名、拼音搜索，查看来源与署名，选择影片并播放。每次播放重新核对影片编号、频道、许可及文件，选取最高 720p 的可用 HTTPS MP4。播放进度保存在本机，播放地址不写入片库。
- 「红果短剧」提供真人剧、综合、漫剧和 AI 剧四个热播榜，每榜实测 20 条，跨榜可能重复。支持当前榜单内搜索、简介、官网公开的分集和首集预览。其余分集由系统浏览器打开官网，没有浏览器时可复制链接。实测《与君朝朝赴明月》详情列出 3 个分集链接，首集预览 10.08 秒。《异域新序第二季》《卿本红尘却相宜》预览也约 10 秒。实际剧目、分集和试看时长以官网为准。
- 参考 guoapp 的榜单、详情及按集解析流程。其 DEVELOPMENT.md 和构建工作流说明内置源取自私有模块，本地 bundled 目录只有 .gitkeep。此版本独立读取红果官网公开页面的结构化数据。未取得红果全剧播放授权，未接入该私有模块或账号。官网若更改页面结构，预览或榜单可能暂时不可用。

| 应用内合集 | 官方频道提供的 CC BY 影片 |
| --- | --- |
| 欢乐搭档 | Caminandes 3、The Daily Dweebs、Big Buck Bunny |
| 奇境漫游 | Spring、Cosmos Laundromat |
| 画中世界 | Glass Half、HERO |

## 验证证据

| 项目 | 实际结果 | 复核位置 |
| --- | --- | --- |
| 依赖、格式与自动化 | CI 锁定依赖与格式检查通过，本地静态分析零问题，74 项测试通过 | .toolchain/hg-check.log、hg-final.log |
| 真实目录与媒体 | 7 部影片均通过片名查询、详情解析、HTTP 206、4096 字节及 MP4 文件头校验。红果四榜、首条详情和预览校验通过 | .toolchain/hg-streams.log、hg-probe.log |
| Windows 原生播放 | 两部在线影片走时，暂停、快进、切集、返回及续播通过。红果首集预览实际走时，暂停后返回详情。离线发行版通过 5 秒和 10 秒进度检查 | .toolchain/hg-native.log、app/integration_test/stream_test.dart |
| 遥控回归 | 浏览器配对、搜索、选集、暂停、下一集、重试和重连通过 | .toolchain/hg-browser.log、hg-phase.log |
| 发行包 | 两个 APK 和 Windows 的 32 个发行文件逐项核对 SHA-256，两平台各 13 项资源与源码一致，提交、运行号和依赖锁通过 | verified.json、各目录的 release-manifest.json |

所有 7 部影片都做了媒体范围读取，Windows 联网集成测试选取其中两部验证交互，未逐片播放至片尾。可从项目根目录运行 python -B .toolchain/verify_delivery.py 49266952080 复核对应提交的产物。

## 安装与校验

Windows 用户请完整解压 ZIP 后运行 windows-x64/xingyu.exe。压缩包在本地由下载目录生成，已逐项复核含清单的 33 个文件。主程序、Flutter、视频和链接插件均为 x64。

Android 应用标识为 studio.xingyu.xingyu，最低 API 24，目标 API 36。ARM32 版本码 1001，ARM64 版本码 2001。两个包均含联网权限，通过 v2 验签且共享同一调试证书，仅供内测。详见 android-internal/verification.txt。未连接 Android 或鸿蒙设备，未安装系统组件。

| 文件 | SHA-256 |
| --- | --- |
| android-internal/app-arm64-v8a-release.apk | 5400d2229a1d5569c55295c136d178384bdd1699f5bb71c0ae6ae05ccd4de46b |
| android-internal/app-armeabi-v7a-release.apk | ca866fb90140295d6069a7f878ccc371c0fff213aa16778361aa9ecf6a667970 |
| xingyu-34b2814-windows-x64.zip | ee1fd06006830c91242e3867e7e431a59d3d59ff69662fc75223a636567f55d3 |
| windows-x64/xingyu.exe | c98d6ccc9676522742abe3d15fc1e0166d59ff872d6009af3e816399bdcde35c |
