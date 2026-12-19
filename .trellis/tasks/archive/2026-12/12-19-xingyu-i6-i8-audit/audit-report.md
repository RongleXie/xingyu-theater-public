# 星屿剧场 I6-I8 完整复审报告

复审日期：2026-12-19

## 结论

I6-I8 应用功能和公开交付链路已得到当前证据支持。公开仓库运行 `50341089344` 成功，Ubuntu、Windows 和 release-pair 均通过。私有仓库最近运行 `50330847986` 没有启动构建作业，失败原因是 GitHub 账户付款或支出限制。

## 证据

| 范围 | 结论 | 证据 |
| --- | --- | --- |
| I6 红果发现 | 已证实 | `hongguo_feed.dart` 更新时间，`hongguo_home_test.dart` 的加载、失败、重试、焦点和详情返回测试，`hongguo_widget_test.dart` 的排序和返回测试 |
| I7 手机遥控 | 已证实 | `remote.dart`、`lounge_remote.dart`、`remote_web/index.html`，`remote_test.dart` 的 generation、seek、speed 和状态测试 |
| I8 可访问性 | 已证实 | `screens.dart`、`discover.dart`、`hongguo_home.dart` 的语义节点和焦点隔离，公开 CI offline tests 与 golden 对比通过 |
| Golden 基准 | 已证实 | 本地和公开镜像各有 21 张 PNG，公开 CI 的 Compare visual baselines again 成功 |
| Android 构建 | 已证实 | 公开运行 `50341089344` 的 Build Android internal releases 成功，release-pair 成功 |
| Windows 构建和播放器 | 已证实 | 同一运行的 Windows release 和 Exercise Windows player 成功 |
| 公开快照边界 | 已证实 | `check_public_snapshot.py` 通过，公开仓库为 `RongleXie/xingyu-theater-public` 且为公开仓库 |
| 源码指纹 | 已证实 | 私有和公开 staging 指纹均为 `6ba3c29911f03e0f8660d22e23aefdafb428fdac9d940538ac2e71c73d5040d` |
| mirror verifier | 已证实 | `verify_delivery.py` 报告 private_files=82、public_files=81、byte_differences=[]，差异是公开排除项 |
| 远程搜索 | 已证实 | `node app/tool/check_remote_search.mjs` 通过 8 个标题、8 个首字母、分类和分集 |
| 私有 CI | 外部阻塞 | `50330847986` 两个构建作业均未启动，GitHub 报告付款失败或 spending limit |
| 实机验收 | 未证实 | Android、鸿蒙和本机 Windows 交互未在本轮执行 |

## 工作区和交付风险

- 私有 `main` 为 `2a13375`，包含应用提交、规范、任务归档和会话日志。公开 `main` 为 `8ebc782`，只保留清理后的应用快照。两者 HEAD 不同属于双仓维护策略，应用范围指纹相同。
- 私有工作区有未跟踪的 `.agents`、`.codex`、`.trellis`、`.toolchain`、`dist` 和分析报告文件。它们没有进入公开镜像。本轮未删除。
- 公开镜像跟踪 21 张 golden PNG 和 `README.md`。本地 `app/test/goldens` 的 22 个文件包含这 21 张 PNG 加 README，不存在额外 PNG。
- 旧的私有 CI 失败记录不能作为源码失败证据。最新私有运行的阻塞发生在 runner 启动前。

## 后续建议

1. 继续把私有仓库作为源码和 Trellis 记录源，公开仓库作为清理后的 CI 快照。
2. 账务限制解除后重新触发私有 CI，核对结果与公开运行一致。
3. I9 单独安排 Android、鸿蒙和 Windows 实机验收，并记录设备、系统、架构和播放结果。
4. 后续清理任务单独列出临时文件，避免在功能复审中删除用户可能仍需的分析材料。
