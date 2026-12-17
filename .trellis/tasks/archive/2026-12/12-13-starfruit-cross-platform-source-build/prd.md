# 星果短剧跨平台源码建设

## Goal
依据已分析的本地客户端样本，创建并实际验证原创 Flutter 客户端源码，支持 Android ARM32、Android ARM64、Windows x64 和电视到手机的局域网遥控。

## Current evidence
- 技术基线见工作区 星果短剧客户端技术分析与源码构建方案.md。
- 样本是预编译第三方客户端。不得复制其 AOT、私有 native library/协议、原服务接口/凭据、商业媒体、签名密钥、商标或专有设计。
- 主机目前未检测到 Flutter/Dart、Android SDK/adb 和 Windows C++ 工具链。本目录没有 Git 产品源码工程，应用尚未创建、构建或运行。环境和样本哈希见同任务 research/environment-and-samples.md。

## Scope
- 新建完整 Dart/Flutter 多平台工程、平台 runner、锁定依赖、自有离线 fixture、测试、CI 和可重复构建说明。
- 离线实现原创首页、榜单、中文搜索、剧集详情/选集、TV/键盘焦点、收藏、预约状态、进度恢复和错误状态。
- Android 使用 Media3/ExoPlayer，Windows 使用 Media Foundation，分别播放自有或获授权测试媒体。
- 新写响应式手机遥控网页和仅限局域网的配对服务，TV 与手机共享唯一播放控制器。
- 实际构建 ARM32/ARM64 APK 和 Windows x64 release，并验证 Android API 24 兼容目标与 Windows 目标环境。
- 用 Trellis 记录任务、工程设计、实施顺序、项目规格与实际验证证据。

## Out of scope
- 运行样本、破解付费/DRM、调用或重放第三方产品接口、取得商业视频内容。
- 复用样本快照、私有库、商标、签名凭据或专有视觉资源。
- 宣称未设备验证的 codec/生产目录、会员、广告或公网部署能力。
- 用计划、mock、预编译样本替代源码构建和运行验收。

## Requirements and acceptance
- R1 原创离线数据支持 browse、榜单、中文搜索、详情、焦点导航、收藏/预约与恢复状态。无网络也能操作。
- R2 共用 Dart 播放 API 分别适配 Android 和 Windows 原生播放器，支持加载、播放/暂停、seek、切集、恢复进度、释放与错误恢复。
- R3 Android API 24+ 分别生成 ARM32 和 ARM64 release APK。真实解析并记录 ABI、package ID、SDK、版本、签名和 SHA-256。
- R4 Windows x64 release 在具名、干净的受支持环境启动、导航并播放授权测试媒体，检查运行时依赖。
- R5 新的 TV/phone 同 LAN 配对、搜索、控制、状态同步与撤销/过期/重连流程真实运行。
- R6 锁定工具和依赖，实际执行 lint、分析、测试、分平台源码构建与设备验收。不运行的项保持未完成。
- AC1 清洁环境从锁定源码解析、分析、测试和构建通过。
- AC2 断网启动并完整浏览/搜索/详情/D-pad/错误态，用户状态重启后保留。
- AC3 分别构建并校验两份 Android ABI APK 的实际 manifest、签名及 hashes。
- AC4 两 ABI 与 Windows 均在具名 target 播放授权媒体并验证暂停、seek、切集、恢复与播放错误。
- AC5 手机网页真实配对 TV，浏览搜索、控制并同步状态，通过过期/错误凭据/撤销/重连检查。
- AC6 完整测试及运行记录、工具版本、产物和未验证目标可复核；未安装 SDK 不算通过。

## Decisions and open questions
使用独立原创产品源码与新 app identity，fixture 离线可用，不依赖星果线上服务。遥控 listener 默认关闭，用户显式启用并配对。正式品牌、内容源、组织凭据及公众发布不包含在当前源码构建范围。无需额外产品决策即可完成规划。

## 视觉返工 2026-12-13
用户连续指出还原度不足。视觉验收独立于源码编译。现有静态资料只能确认手机端黑白主题、六个入口、剧集信息与播放操作，不能据此断言原版 TV 首页。以原创图像、电视可读字号、内容密度和方向键焦点整改当前成品，保留参考截图对照待验。
用户已提供 1264×681 TV 首页参考图。电视端以截图为准，手机端六栏仅适用于手机。电视顶部发现、追剧、最近观看、新剧日历、新剧推荐、排行榜，左右工具区，轮播双操作、热门剧六列。保留自有片库并使用独立许可的剧照素材，不将原图、商用海报或截图文字写入发行包。坐标表见 research/layers.manifest.json。
