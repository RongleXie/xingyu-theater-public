# P2 implementation progress

日期：2026-12-20

已实现第一切片：

- profile_store.dart 提供版本化用户资料、管理员标记、站源集合、下载权限和当前用户持久化。
- 启动时将旧单片库迁移到管理员 profile，用户切换使用各自的 library.json 路径，并迁移红果缓存和下载元数据/文件。
- 管理员可以创建普通用户、配置站源白名单和下载权限。发现、在线片库、遥控与下载入口按当前 profile 权限拦截。
- diagnostics.dart 对 URL、令牌、Cookie、密码、签名和账号字段做脱敏，支持生成脱敏 JSON。
- app_capabilities.dart 明确声明当前尚未实现的 PiP、投屏、弹幕、后台音频和 OHOS 能力及可见原因。
- update_manifest.dart 校验 HTTPS 更新地址、版本和 SHA-256 字段，提供版本比较。
- playback_features.dart 的片头/片尾跳过接入播放器与设置页，已保存进度可展示累计进度摘要。
- verify_platform_manifest.py 实际核对 OHOS manifest 路径边界、产物存在性和 SHA-256。
- proxy_settings.dart、crash_evidence.dart、remote_switch.dart、danmaku.dart 和 notifications.dart 提供代理、崩溃证据、远程开关、弹幕解析和追剧通知的数据层契约。
- DownloadStore 现在支持真实 HTTP 传输、暂停取消、分段续传、路径边界、跨实例合并和退出时暂停。
- 新增用户资料、诊断、平台能力和更新清单测试。

已运行：

- dart format，通过。
- dart analyze lib/diagnostics.dart lib/app_capabilities.dart，无错误，只有风格提示。
- git diff --check，通过。

仍待完成：

- 诊断、更新清单、能力显示还没有接入完整的网络下载和系统安装流程。
- 代理、崩溃证据、远程停用、弹幕、PiP、投屏、真实观看时长、追剧通知、日历提醒和 OHOS 工程仍未实现。
- Flutter widget/analyze、Android/Windows 构建和实机平台验收因当前 SDK 缺失尚未执行。
