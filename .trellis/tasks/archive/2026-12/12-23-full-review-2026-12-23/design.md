# 技术方案

## 目标

在复核现有交付证据的基础上，为已追剧的红果剧目提供可核实、按用户隔离的新增分集提示。报告和后续实现只依赖官网已经列出的剧集。

## 数据流

Library.following stable series IDs
  -> HongguoSource.detail(series ID)
  -> validate matching series and explicitly listed episodes
  -> compare latest listed episode with profile-scoped seen position
  -> persist snapshot through the Library file queue and lock
  -> render update count, cached state, retry and details navigation

## 边界与契约

- 追剧 ID 使用现有 hg-<seriesId> 稳定标识。请求与响应仍通过 HongguoSource.detail 的剧号校验。
- “新增”依据成功详情响应中官网明确列出的最大分集号。总集数或摘要不作为可播放分集，也不生成播放 URL。
- 更新状态保存在当前 profile 的用户数据范围内。存储变更遵循 Library 的绝对路径队列、文件锁、临时文件原子替换、最新快照合并和重启恢复契约。
- 只在进入追剧页或用户主动刷新时请求追剧详情。请求并发需有界，部分失败不能抹掉其他剧目成功结果。
- 详情成功后可将该剧已读位置推进到当前已列出的最高分集。只有剧号和详情身份通过校验后才能推进。
- 失败时保留最后一次成功状态，并显示可重试的剧目级错误。空追剧、无新集和不可用内容分别呈现。
- 用户交互优先使用应用内提示和焦点可达的操作。当前版本不调用系统通知服务。

## 兼容和迁移

- 新增状态要兼容现有 library.json。若在片库内增加字段，读取旧片库时默认空状态，旧版本可忽略附加字段。若不能保证旧版本回写安全，则将状态放在 profile 专属旁路文件并采用同样的锁定和原子替换。实现前根据现有 schema 和并发行为选择较小方案。
- 不迁移、复制或上传代理凭据。
- 离线模式显示最后成功状态，首次从未成功加载时显示空或未同步状态。

## 错误处理

- 维持分集、剧号和源身份不匹配为显式数据错误。
- 对超时、挑战页面和官网暂时不可用保留已有内容，提供按剧目重试。
- 存储错误遵循现有临时片库恢复语义，不销毁播放器，也不覆盖其他窗口的最新数据。
- 只记录可供用户理解的错误阶段，不输出私有路径、代理凭据或响应原文。

## 验证和回滚

- 单元与 widget 测试覆盖身份校验、列表变化、重复刷新、部分失败、恢复缓存、profile 隔离、焦点和返回导航。
- UI 视觉变化通过公开 CI 的现有 golden 流程审阅。
- 公开 CI 检查 Android/Windows 兼容、Windows 播放器、产物 manifest 和 release pair。live 源检查按验收计划运行。
- 数据状态可通过恢复原片库快照回滚。新增字段应允许旧快照安全读取。

## 独立后续门槛

- 更新安装需要稳定发行渠道、发布者身份验证和平台包格式。当前只保留 HTTPS 清单元数据检查。
- 弹幕需要确认来源、授权、格式和时序策略后再设计播放叠加层。
- OHOS 需要 Flutter OHOS 工具链、有效签名登录和可连接测试设备，且必须生成真实 HAP 和真机证据。
- 私有 Actions 额度预计在 2027-01-01 重置。公开 CI 在此之前继续承担构建验证。
