# 当前版本完整复审

复审日期：2026-12-23

## 总结

Android 和 Windows 主链路有近期公开 CI 构建和播放证据。红果榜单、详情、首集公开试看、profile 代理、离线缓存、远控及本地片库已有实现。当前最清晰的用户功能缺口是追剧列表只保存剧号，没有识别已列新集数或提醒用户。更新包安装、真实弹幕、生产远程开关和 OHOS HAP/真机仍未闭环。

## 仓库和源码

- 私有远端 main 为 920ab3ccf75ad95241a0604bde66a45a564d7e66。本地 HEAD 为 6271c6357de0387cdc2d9fc63112b3c5549135db，新增的是本地复审报告提交，尚未推送。
- 本地 app 与私有 origin/main 没有源码差异。当前应用源码指纹为 47848be75073ba31dadfa3179522a666c9688bb094761f23ff69a140682df242，与公开运行 51096523185 的 Android 和 Windows manifest 一致。
- 公开 main 为 e63a81fc168ea4b4ffd65b0e7621ebf6805217fe。

## CI 与交付物

- 公开运行 51096523185 于 2026-12-22 成功，覆盖 Flutter analyze、离线测试、视觉 golden、Android/Windows 发布构建和 release-pair。保存在本机的 Android、Windows manifests 共列 35 个文件，逐项 SHA-256 检查为 35 匹配、0 缺失或不匹配。
- 公开运行 51104056753 于 2026-12-22 成功，使用同一公开提交并启用 live 检查。Linux 生成 Android 产物，Windows 生成 Windows 产物并运行 Blender、红果首集试看、HTTPS 播放与续播检查。该运行的 release-pair 校验通过。live 证据来自 Windows job，不构成 Android 实机播放证明。
- 私有最新运行 51093616441 的两个 build job 均无执行步骤即失败，与 Actions 额度耗尽状态一致。公开仓库当前承担构建验证。额度通知给出的重置日期为 2027-01-01。
- 本机 PATH 没有公开 CI 固定的 Flutter 3.50.3。外部现存 OHOS Flutter SDK 为 3.50.0+ohos-1.4.3。当前 .dart_tool/package_config.json 还指向不存在的旧 SDK 路径。将临时目录改到项目缓存后，Flutter 测试仍因 package config 缺失 SDK 导入失败；离线 pub get --enforce-lockfile 又因 OHOS SDK 钉住 test_api 0.7.12、项目锁定 0.7.14 而拒绝解析。因此本轮 Flutter 测试/analyze 未获得有效执行结果，未安装组件。

## 功能边界

- 红果默认展示综合热播榜。搜索按需加载八个榜单。详情只接受核实过的系列和官网明确列出的分集，应用内仅播放官网公开首集试看，其他分集前往红果官网。
- 个人片库和追剧 ID 已按用户隔离，文件写入有队列、锁和原子替换。本轮应用内追剧更新提示已写入工作区，新增分集快照使用 profile 级红果缓存，并支持刷新、失败重试和详情已读。
- 崩溃证据已接入并脱敏。更新页面只核验 HTTPS 清单和版本，未下载或安装更新包。远程开关是只读诊断。弹幕解析与追剧通知目前只有模型/解析器和服务测试，没有播放叠加或通知交付。
- OHOS 目录是包身份与 manifest 约定，尚无原生 Flutter 工程、真实 HAP 或真机记录。既有探针需要签名登录，且 hdc 没有连接设备。
- PiP、投屏、弹幕、OHOS 播放器等未实现能力在界面标为暂不支持。

## 风险排序

- P1：追剧用户缺少分集更新感知。本轮已实现应用内新增集数列表、刷新和已读状态，并按 profile 隔离。新追剧徽标有 widget 交互回归，目前没有专属像素基准，需在可用 Flutter CI 中补审视图。
- P1：如果 OHOS 是发布目标，当前没有可安装 HAP 或真机证据。签名和设备就绪前无法验收。
- P2：更新清单未连接可验证发行包、签名和平台安装流程。
- P2：弹幕缺少确认的数据源和授权，追剧通知没有接入系统服务。
- P2：私有 CI 当前因额度不可用，需要在额度恢复后单独复核；此前公开 CI 正常。
- P3：工作区有已暂存的历史 Trellis 归档及未跟踪的 Trellis 配置、技能、报告和 .artifacts。它们没有应用代码差异。由于其中部分状态不属于本轮创建，暂不清理或纳入产品提交。

## 建议执行顺序

1. 完成应用内追剧更新提示的公开 CI 验证，并补审新徽标与状态布局。
2. 另行决定更新分发地址、签名验证和平台安装方案。
3. 确认弹幕来源和许可后再做播放叠加层。
4. 在签名和可连接设备可用后推进 OHOS HAP 与真机播放验收。
5. Actions 额度恢复后复核私有主仓 workflow 状态。




## 本轮实施与 CI 结果

- 功能提交：私有分支 46ffd20，包含追剧分集快照、刷新、失败重试、更新徽标、详情已读、profile 隔离和回归测试。
- 规范提交：3973979，记录 profile 级 Hongguo following update snapshot 契约。
- analyzer 修复：a26256b，将新增字符串拼接改为插值。
- formatter 修复：4cd9036，按 CI 固定 Dart formatter 对齐追剧测试格式。
- 公开镜像应用提交依次为 6494f23、096f3a0、65351e0。私有规格和 Trellis 文件没有同步到公开镜像。
- 公开 CI 运行 51243996615 于 2026-12-23 成功。Ubuntu、Windows 和 verify-release-pair 均成功，覆盖 analyzer、离线测试、视觉证据、Android/Windows 构建和发布配对校验。
- 运行下载到 .artifacts/51243996615/。Android 与 Windows manifest 均指向提交 65351e050acfed6e971b5438438415da7fa1c2af、运行 51243996615 和源码指纹 7a4da8403ab8b8534a126869d1d404d0f8f7cc50a58a6dbe3e0f0c9fdee70c8c。本地逐项核验 35 个文件，35 个匹配、0 个缺失或不匹配。
- 新追剧徽标和状态布局有 widget 交互回归，未新增 golden PNG。后续可在有设计基准时补像素审阅。
