# 后续版本收尾与发布准备

## Goal

把 I6–I8 当前版本整理成可复核的交付状态，明确双仓同步、CI 账务阻塞、历史产物和实机验收的剩余边界，形成下一步可执行的发布准备结果。

## Background and confirmed facts

- 私有仓库为 `RongleXie/xingyu-theater`，本地 `main` 为 `9a52ea3`，比 `origin/main` `2a13375` 多出 6 个仅含复审报告、任务归档和会话日志的提交。
- 公开镜像当前为 `8ebc782`，公开 CI run `50341089344` 已成功完成 Ubuntu、Windows、Android、release-pair、离线测试和 21 张 golden 校验。
- 私有 CI run `50330847986` 在作业启动前被 GitHub 账户付款或 spending limit 阻塞。
- 私有和公开源码指纹一致，`verify_delivery.py` 已报告 `private_files=82`、`public_files=81`、`byte_differences=[]`。
- 红果发现、搜索、首集试看解析、远控 seek/speed、播放状态和无障碍覆盖已经存在，并有公开 CI 证据。
- 根目录 APK/EXE、`dist` 和 `.toolchain` 是历史材料，当前没有最新提交 manifest，不能作为 I6–I8 发布产物。
- Android 真机、鸿蒙远程设备、本机 Windows 手工交互和实时红果源均未完成本轮验收。

## Requirements

### R1. 交付证据整理

保留最新公开 CI run、release manifest、release-pair 哈希、公开边界检查、双仓源码指纹和远程搜索检查的可复核记录，并明确私有 CI 账务阻塞不等于代码构建失败。

### R2. 双仓维护边界

确认私有仓库继续保存 Trellis、会话和分析材料，公开仓库继续只保存清理后的应用快照。公开镜像不得包含本地缓存、密钥、原始样本、分析报告或工作区管理文件。

### R3. 历史材料处置

对根目录历史 APK/EXE、`dist` 和 `.toolchain` 给出明确处置结果，并确保处置后不会被误认为当前版本发布产物。

### R4. 剩余验收清单

记录 Android、鸿蒙、Windows 手工交互、实时红果源和私有 CI 账务恢复后的复跑条件，给出每项的前置条件和完成判据。

## Constraints

- 继续沿用现有环境和公开 CI，不安装系统组件。
- Android 暂不进行实机验证，鸿蒙远程地址也不在本任务内执行安装。
- 不把历史 APK/EXE 作为当前版本产物，不因私有 CI 账务阻塞修改应用逻辑。

## Acceptance Criteria

- [ ] 形成一份可复核的发布准备报告，引用最新公开 CI、manifest、哈希和边界检查证据。
- [ ] 私有仓库与公开镜像的维护边界、同步方式和 CI 账务状态记录清楚。
- [ ] 根目录历史产物、`dist`、`.toolchain` 的处置结果可验证，且不会污染公开镜像。
- [ ] 剩余实机、实时源和私有 CI 复跑事项带有明确前置条件与完成判据。
- [ ] 公开快照检查、交付镜像检查、静态工具检查和工作区差异检查通过。

## Decision

- 已确认直接删除根目录历史 APK/EXE、`dist` 和 `.toolchain`。删除前记录明确路径、文件数量和总大小，删除后验证三类目标均不存在，并在交付报告中记录不可恢复风险。
