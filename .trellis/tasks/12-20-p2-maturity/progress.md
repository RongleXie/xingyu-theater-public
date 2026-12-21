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

## 2026-12-21 CI 回归修复

- 公开镜像此前缺少 P0/P2 相关 23 个源文件。已从私有 HEAD 重建允许公开的 app 与 workflow 快照，并通过 check_public_snapshot.py 与 verify_delivery.py。私有源 105 项、公开源 104 项，文件差异为空，排除项为本地渲染测试。
- DownloadStore 续传测试复现暂停与响应 chunk 的竞态后，暂停路径等待已刷新的首个 chunk，并在打开锁文件前重新创建元数据目录。
- 发布检查器对续播进度过于苛刻。短媒体在接近末尾时完成会把进度归零，故第一进程只需一个已落盘检查点，第二进程必须保留正常的 6 秒启动等待并在媒体结束前确认进度增长。
- 公开 CI 50738651669 的格式检查通过，Windows Release 编译通过。失败证据包括 path_provider 被测试注入绕过时仍被调用、widget fake 启动了真实下载文件 I/O、两个测试断言与当前线路/片尾跳过契约不符，以及 84 条可自动修复的 lint info。
- 当前分支已修复上述启动与测试问题，应用和测试代码已用 dart fix --apply 清理 84 条 lint，随后 dart fix --dry-run 显示 Nothing to fix，dart format 60 个文件无改动。
- 本地可运行的 OHOS manifest、发布清单和发布配对 Python 测试均通过，共 3 个用例；check_release.py 和交付校验脚本语法通过。
- Windows release helper 保留 6 秒启动等待与至少 5 秒续播增长门槛，避免短媒体从头播放也能误通过。
- 公开 CI 50744088345 已验证格式、Flutter analyze、视觉 golden 和公开边界通过；offline suite 只剩 Slider fake backend 与下载首块暂停测试竞态。窗口测试预加载复用同一个 fake decoder 会错误释放活动播放器，现改为每次工厂调用创建独立 decoder。下载测试会等首块到达客户端后再暂停，错误 Range 响应现在立即返回 416，避免测试挂起。该轮 Windows 发布构建已通过。
- 该轮 Windows 播放器检查实际失败于验收器读取旧根片库。第二次启动触发管理员片库迁移到 profiles/admin/library.json，检查器仍轮询根 library.json。脚本现按 profiles.json 的 currentId 读取活动片库并校验 ID 边界。
- 公开 CI 50746673205 验证格式、analyze、golden 和 Windows Release 构建通过。offline suite 的 Slider 测试仍因 fake decoder 被同一实例预加载而释放；下载测试未等客户端实际收到第一块就发起暂停。Windows 首个空 profile 续播通过，legacy profile 二次启动仍读旧根库，现修复 localOnly 下的活动 profile 选择并补迁移后重启回归。
- 公开 CI 50748764999 验证 Windows Release 构建和播放器检查通过，首次与 legacy profile 的跨进程续播均通过；Linux format、analyze、golden 和公开边界通过。offline suite 只剩暂停续传测试服务器以 Content-Length 声明完整 10 字节却停在 5 字节，改成 chunked 响应后再验证暂停点。
- 私有 Actions 运行 50737649819 创建后即失败且没有执行步骤，当前账号 Actions 分钟已耗尽。公开 CI 下一轮仍需证明 analyze、offline tests、Windows player、Android、Windows 和 release-pair 全绿。
