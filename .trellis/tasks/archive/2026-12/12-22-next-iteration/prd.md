# 星屿剧场下一阶段迭代

## Goal

根据完整复审结果推进下一阶段能力，把已存在的数据模型转成可验证的运行时能力，补齐公网 live 验证、双仓 CI 维护边界和 OHOS HAP/真机交付链路。

## In scope

1. Live source verification. 公开 CI 手动验证 Blender、Hongguo、HTTPS Range、原生暂停和续播。
2. Runtime maturity. 接入崩溃证据、更新清单、远程开关、弹幕和追剧通知，保持失败可见。
3. CI and dual repository maintenance. 固化公开镜像构建职责、私有额度阻塞、artifact 保留和公开快照边界。
4. OHOS delivery. 建立原生工程边界、包身份、HAP 构建、manifest 校验和真机播放证据。

## Confirmed facts

- Android 与 Windows 主链路已有公开 CI 成功证据，构建产物和哈希已复核。
- Hongguo、Blender、下载和原生媒体的 profile 代理链路已接入。
- `CrashEvidenceStore`、`UpdateManifest`、`RemoteSwitchVerdict`、弹幕解析和追剧通知目前有模型与测试，但没有完整运行时服务接入。
- 公开 workflow 支持 `live=true`，最近成功运行没有启用 live 检查。
- OHOS 当前只有发布边界文档、示例 manifest 和验证脚本，没有 HAP 或原生工具链证据。
- 用户已确认将 OHOS HAP 与真机验收纳入本轮。

## Constraints

- 本机不安装 Android、Visual Studio 或 OHOS 系统组件。OHOS 必须使用现有 CI、指定工具链或明确记录为阻塞。
- 公开仓库不包含代理凭据、密钥、原始样本、内部 Trellis 文件或本地构建缓存。
- 本地播放和片库在远程服务失败时必须保持可用。
- 更新安装和 OHOS 原生播放必须有平台级证据，模型和清单示例不算完成。

## Acceptance criteria

- [ ] 公开 live run 对 Hongguo、Blender 和 HTTPS 播放产生可追溯结果。
- [ ] 崩溃证据、更新、远程开关、通知和弹幕有运行时入口、失败状态和测试。
- [ ] 双仓维护和 CI 账务边界形成可执行文档与检查。
- [ ] OHOS 有真实 HAP、package identity、release manifest、SHA-256 和设备播放/暂停/续播证据，或将阻塞原因记录为明确未完成项。
- [ ] 所有新增能力通过公开 CI 或指定平台工具链验证，未引入凭据或公开快照泄漏。
- [ ] Android/Windows 既有构建、播放、片库和代理回归保持通过。
