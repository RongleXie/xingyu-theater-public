# 当前完整复审

复审日期：2026-12-23

## 当前交付结论

公开镜像提交 65351e0 已通过公开运行 51243996615。Ubuntu、Windows 和 release-pair 均成功，追剧更新实现已经完成交互和运行时回归。Android/Windows 产物 manifest 指向同一提交和 run，35 个文件的本地哈希核验全部通过。

本轮新增追剧更新 visual golden fixture，覆盖 empty、loading、cached failure、cold failure 和 new episode badge 五种状态，三档尺寸和固定海报/字体约束已写入测试。Windows 启动恢复竞态已修复，候选运行 51289803691 的 Windows job 成功通过启动测试、release 构建和播放器流程。

视觉专用运行 51357017270 已成功生成、二次比较并上传 15 张 PNG。人工审阅了五种状态的 1264×681 画面，确认徽标、缓存失败保留、冷失败重试、加载状态和刷新/重试焦点位置。普通视觉运行 51370961263 在 `update_goldens=false` 下成功比较已提交的 15 张基准。最终公开构建 51371940471 在 head `8502a2f8274c31e32c470133475d9755084df0ed` 上成功通过 Ubuntu、Windows 和 verify-release-pair。

最终构建的 Android 与 Windows artifact 已下载并展开。两份 manifest 都指向提交 `8502a2f8274c31e32c470133475d9755084df0ed`、运行 `51371940471` 和相同的 sourceTreeSha256 `71727c1d7e7a50741bee62db26c2d648e771ae6ec47ddc7befc982638f58027a`。Android 两个 APK 和 Windows 33 个 manifest 文件共 35 个 SHA-256 全部匹配。

实施分支已推送到私有仓库 `feat/follow-update-inbox-12-23`。公开合并 PR #1 因旧基线冲突而关闭，清洁基线 PR #2 已 squash merge。公开 main 合并提交为 `46855d4f90a116029f70779306d2d7b01147e51d`，最终 main CI `51398218928` 的 Ubuntu、Windows 和 verify-release-pair 全部成功。

最终 main 的 Android 与 Windows artifacts 均已下载。两份 manifest 指向提交 `46855d4f90a116029f70779306d2d7b01147e51d`、运行 `51398218928` 和源码指纹 `71727c1d7e7a50741bee62db26c2d648e771ae6ec47ddc7befc982638f58027a`。35 个列举文件 SHA-256 全部匹配。

最后的视觉确定性修正已合并到公开 main，提交 `9efb4d342b7271c26d7ade9c7107e37d2d742e75`。专用视觉比较 `51441622299` 成功，最终 main 构建 `51444574970` 的 Ubuntu、Windows 和 verify-release-pair 全部成功。

## 下一轮缺口

- 早期视觉运行 51309268068、51306639658 的挂起问题已修复，最终视觉和普通比较均通过。
- 早期主 workflow 51289803691 的 Ubuntu 全套离线测试曾在 40 分钟限制内被取消。最终完整构建 51371940471 已通过 Ubuntu、Windows 和 release-pair。
- 私有主仓远端仍落后公开镜像，私有 Actions 仍因额度阻塞。公开镜像是当前构建权威，双仓同步边界需要继续保持清晰。
- 本地 .artifacts/ 约 583 MB，属于未跟踪下载副本。它们不能进入仓库，但保留多个历史 run 会增加工作区噪声。
- OHOS、更新安装、弹幕、系统通知和生产远程开关仍未闭环。

## 推荐实施顺序

1. 保持公开镜像作为当前构建权威，待私有 Actions 额度恢复后单独复核私有主仓。
2. 另行规划 OHOS、更新安装、弹幕和系统通知，不在视觉任务中混入外部阻塞。
3. 不清理工作区未跟踪的 `.artifacts/`、Trellis 脚手架和报告文件，继续禁止它们进入公开镜像。
