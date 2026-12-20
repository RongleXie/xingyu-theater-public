# P2 implementation progress

日期：2026-12-20

已实现第一切片：

- profile_store.dart 提供版本化用户资料、管理员标记、站源集合、下载权限和当前用户持久化。
- diagnostics.dart 对 URL、令牌、Cookie、密码、签名和账号字段做脱敏，支持生成脱敏 JSON。
- app_capabilities.dart 统一声明 PiP、投屏、弹幕、后台音频和 OHOS 能力，并为不支持的平台提供可见原因。
- update_manifest.dart 校验 HTTPS 更新地址、版本和 SHA-256 字段，提供版本比较。
- 新增用户资料、诊断、平台能力和更新清单测试。

已运行：

- dart format，通过。
- dart analyze lib/diagnostics.dart lib/app_capabilities.dart，无错误，只有风格提示。
- git diff --check，通过。

仍待完成：

- 用户资料还需要接入启动流程和片库路径隔离。
- 诊断、更新和能力服务还需要接入设置页与发布流程。
- OHOS 工程、弹幕、PiP、投屏、统计、通知和日历仍未实现。
