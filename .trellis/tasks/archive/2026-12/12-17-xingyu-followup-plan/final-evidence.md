# 后续迭代阶段证据

## F0 CI 并发

- 私有当前 HEAD `6a333df` 的 workflow 仍在 job step 前被账户额度阻断。
- 公开镜像 workflow `49980850463` 成功。
- 公开成功运行通过格式、分析、离线测试、遥控搜索、Android ARM32/ARM64、Windows 发布包和 Windows 播放器。
- 公开旧运行 `49980752721` 被并发策略取消，说明新运行会替换同分支旧运行。

## F1 红果挑战分类

- 提交 `f2fd0e3` 增加 `HongguoChallenge` 类型，并将反爬挑战识别为上游不可用。
- 提交 `6a333df` 修正 Dart 格式。
- 公开 workflow `49980850463` 的 Ubuntu 离线测试、分析和 Windows 播放器均成功。
- 当前官网详情仍返回挑战页，详情兼容和首集试看 live 仍阻断。

## F2/F3

- Android、鸿蒙实机仍无记录。
- Pixel golden 仍需固定 Flutter renderer 和基准图，当前机器没有 Flutter SDK。
