# 星屿剧场完整复审与下一轮优化

## Goal

在追剧更新功能已经通过公开 CI 的基础上，补齐追剧更新页面的视觉回归证据，并把双仓、公开 CI、产物核验和未完成平台能力整理成清晰的交付边界。

## Confirmed facts

- 私有主仓远端 main 仍为 920ab3ccf75ad95241a0604bde66a45a564d7e66。本地工作分支包含追剧更新实现和任务归档提交，尚未同步回私有 main。
- 公开镜像 main 为 65351e050acfed6e971b5438438415da7fa1c2af。公开运行 51243996615 已成功通过 Ubuntu、Windows 和 verify-release-pair。
- 公开运行生成的 Android 与 Windows manifest 指向提交 65351e0、运行 51243996615 和源码指纹 7a4da8403ab8b8534a126869d1d404d0f8f7cc50a58a6dbe3e0f0c9fdee70c8c。本地下载的 35 个列举文件 SHA-256 全部匹配。
- 追剧更新已经有应用内刷新、失败重试、按 profile 保存快照、详情已读和 widget 交互回归。现有 golden 覆盖首页、详情、加载、失败和无试看状态，没有追剧更新状态的像素基准。
- 公开 CI 支持 update_goldens=true，生成候选 PNG 并在同一运行中重复比较。正常 push 不修改 golden 文件。
- 私有 Actions 仍因账户额度不可用。公开镜像承担当前构建验证。
- 本地工作区有未跟踪的 .artifacts/、Trellis 脚手架、技能、报告和配置文件。它们没有进入公开镜像。
- app/ohos/ 仍只有发布边界文档和示例 manifest。没有真实 HAP、OHOS 原生 Flutter 工程或设备播放证据。
- 更新页面只有 HTTPS 清单和版本元数据检查。弹幕解析与追剧通知模型没有完整产品接入，远程开关仍是只读诊断。

## Requirements

1. 为追剧更新页面加入视觉 golden 场景，覆盖无新增、刷新中、失败保留旧结果、失败无缓存结果和新增集数徽标。
2. 视觉场景使用现有固定字体、海报 fixture、DPR 1 和三档尺寸 1264x681、1280x720、750x404。测试不能请求真实网络或创建原生播放器。
3. 新场景必须验证可访问性状态文本、刷新/重试按钮、卡片徽标、焦点和页面尺寸。视觉测试与现有追剧 widget 测试保持职责分离。
4. 公开 CI 生成候选 golden 后，审阅 PNG 和 metadata，再将批准的图片纳入应用提交。普通 CI 运行必须比较全部已提交基准。
5. 记录公开镜像提交、CI run、manifest commit/run、源码指纹、产物哈希和私有 CI 额度状态，形成可复用的发布检查记录。
6. 保持追剧更新、红果剧号校验、profile 隔离、缓存锁、离线片库和 Windows/Android 现有行为不变。
7. 明确 OHOS HAP、更新包安装、弹幕源、系统通知和生产远程开关仍未完成，不用模型测试或示例 manifest 代替平台证据。

## Constraints

- 不安装系统组件，不修改仓库可见性，不向公开镜像上传私有 Trellis 文件、缓存、代理凭据或 .artifacts/。
- Flutter 3.50.3、Dart 3.14.3 和视觉测试使用公开 CI 作为验证环境。
- 安卓实机、OHOS 真机和正式签名不在本轮验收范围。
- 既有工作区未跟踪文件不清理，不纳入应用提交。

## Acceptance Criteria

- [ ] 视觉测试覆盖追剧更新的五种状态，三档尺寸均有基准。
- [ ] 新 golden 使用固定 fixture，不产生意外网络请求，不创建原生 decoder。
- [ ] 公开 CI 通过格式、analyze、离线测试、视觉基准、Android/Windows 构建和 release-pair。
- [ ] 公开产物 manifest 与 run/head commit 一致，所有 manifest 文件哈希通过本地复核。
- [ ] 发布检查记录包含公开镜像 HEAD、私有 HEAD、CI run、产物目录和私有 Actions 阻塞状态。
- [ ] 追剧更新原有 widget、feed、profile 隔离和失败缓存测试保持通过。
- [ ] OHOS、更新安装、弹幕、系统通知和远程开关的完成状态描述准确，没有扩大能力声明。

## Out of Scope

- OHOS Flutter 工程、HAP 签名、真机播放和设备联调。
- 自动下载、校验和安装更新包。
- 弹幕服务接入、播放叠加层和系统通知渠道。
- 修改私有 Actions 额度、仓库可见性或 GitHub 账户计费设置。
- 清理或删除现有未跟踪工作区文件。

## Deferred decisions and blockers

- 更新包的稳定分发地址、发布者签名和平台安装方式尚未确定。
- 弹幕来源与授权尚未确定。
- OHOS 签名登录和可连接设备尚未就绪。
- 私有 Actions 额度恢复后，需要单独复核私有主仓 workflow。
