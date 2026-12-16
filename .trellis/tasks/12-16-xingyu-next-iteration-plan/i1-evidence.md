# I1 实施证据

## 范围

I1 覆盖 R1、R2、R3：播放会话所有权、跨集进度顺序和迟到原生时钟。

## 已完成

- Playback.select 在后端初始化成功后才登记进度会话。失败初始化释放后端，不接管其他窗口的保存权。
- 新会话把正在打开的剧集移动到个人进度顺序末尾。旧集失败写入重试通过 preserveOrder 更新秒数，不改变最近观看集顺序；临时片库重试也保序。
- 主动 seek 建立时钟屏障，迟到且高于允许范围的原生样本不会抬高进度。跨换集重置，结束状态清除。
- 回归测试覆盖初始化失败保留另一窗口写权限、旧集重试保序、迟到高时钟穿过暂停/关闭/重启仍保留回退点，以及 retrySaves 使用保序写入。
- backend 与 frontend 规范已补充对应会话、进度和时钟契约。

## 提交

- 5838a5d fix: preserve playback ownership and progress order [live]
- 53c8ec6 fix: preserve temporary progress order on retry [live]

## 本地验证

- git diff --check 通过。
- node app/tool/check_remote_search.mjs 通过。
- 本机未发现 Dart 或 Flutter SDK，无法在本机运行格式、分析或 Flutter 测试。

## CI 阻断

- 私有 Actions 运行 49683883369 的两个 job 均在首个 step 前退出。GitHub check annotation 明确报告账户付款失败或 spending limit 需要提高。
- 对该运行执行 failed-job rerun 后仍无 steps。新发起的 workflow_dispatch 运行 49684973168 也在 step 前失败。
- 此阻断不是代码测试失败；恢复仓库 Actions 计费后，必须对当前 main HEAD 53c8ec6 重跑 Linux 格式、分析、全量离线测试和 Windows release/player 检查。

## 风险与状态

- seek barrier 对暂停时的异常高时钟保持保守，直到换集、自然结束或新的有效时钟进入目标附近的允许区间。该策略优先保留显式回退点。
- I1 代码已推送，CI 验收受计费状态阻断。I2–I4 仍未开始。

## Actions 配额状态

2026-12-16 GitHub Usage 页面显示 RongleXie 账户本月 Actions 配额已用尽：2000/2000 分钟。账户预算为 0 时会阻止超额运行，配额预计在 2027-01-01 重置。此状态解释了 49683883369 和 49684973168 在 job step 启动前失败。配额恢复后使用当前 main HEAD 53c8ec6 重跑完整 workflow。

## 后续 R1 加固

- b7299b5 fix: claim playback ownership after start [live] 将会话登记推迟到原生 play 成功之后，并增加初始化成功但起播失败的回归测试。
- 当前 main HEAD 为 b7299b5。CI 仍受同一 Actions 计费阻断，未重复触发运行。

## CI 配额恢复方案

| 方案 | 恢复速度 | 隐私 | 成本 | 适用情况 |
| --- | --- | --- | --- | --- |
| 新建公开镜像仓库 | 快 | 需要清理后公开源码和历史 | 标准公开仓库 runner 通常不计入私有分钟配额 | 希望尽快恢复双平台 CI，且可以公开客户端源码 |
| 当前私有仓库启用 Actions 超额预算 | 快 | 保持私有 | 按超出分钟计费 | 源码必须私有，接受账户付费设置 |
| 等待 2027-01-01 配额重置 | 慢 | 保持私有 | 无新增费用 | 不急于验收，继续本地静态排查 |
| 恢复后削减 CI 消耗 | 中 | 保持私有 | 控制在免费额度内 | 将推送检查和 Windows/联网实测拆开，减少重复运行 |
| 迁移到其他 CI | 不确定 | 取决于服务 | 取决于服务 | 已有其他 CI 账户和 Windows/Android runner |

### 推荐顺序

1. 保持当前私有仓库，先等待账户恢复或由账户管理员临时开启小额 Actions 预算。I1 当前代码已经推送，恢复后只需重跑当前 main。
2. 如果需要立即验证且可以公开源码，创建一个清理后的公开镜像仓库。只同步 app 源码、工作流和必要文档，不同步 Trellis 管理资料、原始样本、临时脚本、缓存或任何密钥。保留私有仓库作为内部主仓库。
3. 配额恢复后调整工作流。普通 push 只跑 Linux 格式、分析、离线测试和遥控搜索。Windows 发布包、原生播放和 live 红果检查只在合并候选或手动触发时运行，并加入并发取消旧运行。

### 公开镜像的必要检查

- 逐项检查 Git 历史、分支、标签、Issue、Actions 日志和 release 产物是否含私密信息。
- 确认仓库内没有个人路径、配对码、访问令牌、原始样本和未授权素材。
- 公开镜像与私有主仓库分开维护，公开仓库只接收明确允许公开的提交。
- 公开仓库的标准 runner 通常免收私有仓库分钟费用，但存储、并发、大型 runner 和其他 GitHub 计费项目仍按账户规则执行。

当前 I1 不应把 CI 失败视为代码失败。49683883369、49684973168 的两个 job 都没有执行任何 step，检查注释明确指向账户付款或 spending limit。恢复计费后需要用当前 main HEAD 重新运行完整 workflow。

## 双仓维护模式

- 私有仓库 RongleXie/xingyu-theater 是唯一源仓库。开发、任务记录、未公开决策和最终提交只在私有仓库进行。
- 公开仓库 RongleXie/xingyu-theater-public 是单向清理镜像和 CI runner，不与私有主仓库双向合并。
- 每次发布候选从私有源提交导出无私有历史的源码快照，使用 allowlist，同步 app 源码、公开说明和 workflow。排除 Trellis/Codex/Agent 管理目录、分析报告、本地临时工具、缓存、产物和个人配置。
- 推送公开镜像前扫描凭据、个人路径、配对数据和未授权素材。公开同步提交注明对应的私有源 SHA，公开历史只保留公开快照提交。
- 常规公开 push 执行 Linux 格式、分析、离线测试、Android 构建及 Windows 发布检查。红果/Blender live 和 Windows 原生 HTTPS 实播仅在准备发布候选时手动启用。
- 公共 Actions run 49751517673 已证明镜像可执行双平台 workflow。该次 run 对快照 b7299b5 派生版本完成 Linux 全量离线、Android 双 ABI、Windows release 和本机播放器检查；联网 live 未启用。
- 私有仓库 Actions 配额恢复后，重新运行私有 main 当前 HEAD。没有需求保持私有时，再评估是否将镜像变成唯一公开源仓库；任何变更仓库可见性的决定单独确认。
- 公开仓库目前没有根目录 LICENSE。公开镜像用于 CI，不代表向外部授予代码复用许可。接受外部贡献或鼓励复用之前，需由用户选择并添加许可证。
