# 星屿剧场完整复审

## Goal

对当前 xingguo 版本做一次只读、可复核的完整复审，明确源码状态、双仓边界、CI 结果、构建产物可用性、代理播放链路、用户数据隔离、平台交付能力和未完成风险。

## Confirmed scope

- 私有仓库为 RongleXie/xingyu-theater，公开镜像为 RongleXie/xingyu-theater-public。
- 最新公开 CI 运行 50947634811 对提交 64e01b8 已通过 Flutter analyze、离线测试、视觉基准、Android 构建、Windows 构建、Windows 原生播放器和 release-pair 校验。
- 本地已下载该运行的 Android APK、Windows Release 和 release manifest 到 .artifacts/50947634811/。
- 私有仓库 Actions 账户曾因 Actions 分钟耗尽而无法执行 job。公开镜像承担了实际构建验证。
- P2 已接入 profile 代理到站源元数据、海报、下载和原生媒体 Range relay，并增加了对应测试。

## Requirements

1. 核对当前 HEAD、远端同步状态、未跟踪文件和最近提交。
2. 核对公开与私有仓库的提交边界、公开快照规则和 CI 运行结果。
3. 核对 Android、Windows 构建产物、release manifest、提交哈希和 SHA-256。
4. 核对代理配置的持久化、认证、海报请求、下载请求、原生播放和失败行为。
5. 核对片库、用户资料、站源权限、下载权限和跨用户文件路径隔离。
6. 核对 P0、P1、P2 已实现能力与仅有模型或测试、但尚未接入运行流程的能力。
7. 核对 OHOS 边界是否只有清单验证，明确缺失的原生工具链和真机证据。
8. 输出按严重度分级的发现、证据路径、已验证项、未验证项和后续建议。

## Constraints

- 本轮只读审查，不修改应用代码，不推送新功能，不安装系统组件。
- Flutter、Android、Windows 和 OHOS 的本地工具链可用性必须如实记录，不能把 CI 证据冒充本机证据。
- 不上传原始样本、密钥、代理凭据、缓存或未授权媒体。
- 构建产物只检查现有公开 CI artifact 和本地下载副本，不重新生成平台产物。

## Acceptance Criteria

- [ ] 有一份完整复审报告，覆盖源码、仓库、CI、产物、数据隔离、代理链路、平台能力和风险。
- [ ] 每个关键结论都有文件路径、命令输出或 CI run/artifact 作为证据。
- [ ] 明确区分已实现、已测试、已接入运行流程和仅有数据模型的能力。
- [ ] 明确列出阻断发布的问题、非阻断风险和建议的后续任务。
- [ ] 审查结束后不产生应用代码改动。
