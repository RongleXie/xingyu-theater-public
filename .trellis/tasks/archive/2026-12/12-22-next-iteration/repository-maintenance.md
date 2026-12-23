# 双仓和 CI 维护记录

## Repository roles

- 私有仓库 `RongleXie/xingyu-theater` 是主工作仓库。保留 Trellis 任务、内部报告和本地运维记录。
- 公开仓库 `RongleXie/xingyu-theater-public` 是公开源码镜像和构建验证入口。只同步允许公开的应用源码、CI、必要的公开文档和原创素材。
- 应用提交通过 cherry-pick 同步到公开镜像。不要把私有任务归档、会话日志、原始样本、代理凭据、本地缓存或 `.artifacts/` 上传到公开仓库。

## CI authority

- 公开 `Build theater` 是 Android/Windows 构建和 Flutter analyze/test 的当前验证权威。发布候选要核对 run head SHA、manifest commit、run ID 和 release-pair hashes。
- 私有 Actions 运行 `50947138872` 的两个 job 在任何 step 开始前失败。其证据形态是账户额度阻塞，不是代码构建错误。恢复额度后可恢复私有 CI。
- Live 运行 `51066675551` 在提交 `fe9dbf701be67d8d1ab1257c3b4dcd6b485269aa` 上通过 Blender、Hongguo、HTTPS、Android、Windows 和 release-pair 检查。

## Artifact retention

- Actions artifact 由 GitHub 按仓库策略保存。每个候选发布要下载 Android、Windows、manifest 和视觉证据，并记录本地 run ID 目录。
- 本地 `.artifacts/<run-id>/` 是下载副本，应保持未跟踪，不同步到任何仓库。清理前先保留仍在用的候选版本。

## OHOS gate

DevEco/SDK 和 `hdc` 已安装，但 `app/ohos` 还没有 Flutter OHOS 原生工程，`hdc list targets` 为空，且 `192.168.1.7:42315` 不可达。没有真实 HAP 和连接设备证据前，OHOS 状态必须标记为阻塞。
