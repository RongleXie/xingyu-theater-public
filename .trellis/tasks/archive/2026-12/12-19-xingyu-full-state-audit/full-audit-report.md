# 星屿剧场全量状态复审报告

复审日期：2026-12-19

## 总体结论

I6-I8 当前应用源码和公开交付链路有有效证据支持。最新公开 CI `50341089344` 于 2026-12-18 成功，Ubuntu、Windows 和 release-pair 作业都通过。私有仓库本地 `main` 比 `origin/main` 领先 3 个提交，差异只包含上轮复审报告、归档和会话日志，没有应用源码差异。私有 CI 最新运行 `50330847986` 是账户付款/支出限制，构建作业没有启动。

当前主要运营风险是私有 CI 账务门禁，以及本地留存的历史发布包和开发材料较多。它们没有泄漏到公开镜像，但本地根目录 APK/EXE 没有当前提交 manifest，不能作为 I6-I8 当前版本的正式交付证据。

## 仓库和提交状态

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| 私有仓库 | private，`RongleXie/xingyu-theater` | `gh repo view` |
| 公开仓库 | public，`RongleXie/xingyu-theater-public` | `gh repo view` |
| 私有本地 main | `715b25e` | `git rev-parse HEAD` |
| 私有 origin/main | `2a13375`，本地领先 3 | `git rev-list --left-right --count origin/main...HEAD` 输出 `0 3` |
| 领先提交范围 | `786b493` 审查报告，`3cf03da` 审查任务归档，`715b25e` 会话日志 | `git log --name-status origin/main..HEAD` |
| 应用源码是否包含于领先提交 | 否 | 三个提交只改 `.trellis/tasks` 和 `.trellis/workspace` |
| 公开镜像 | `8ebc782`，工作树干净 | staging `git rev-parse`、`git status` |

私有和公开 HEAD 不同符合双仓策略。私有仓库保留 Trellis/会话记录，公开仓库只保留清理后的应用快照。源指纹均为：

```text
6ba3c29911f03e0f8660d22e23aefdafb428fdac9d940538ac2e71c73d5040d9
```

`verify_delivery.py` 的范围检查报告 `private_files=82`、`public_files=81`、`byte_differences=[]`。一个被跟踪私有文件 `app/tool/render_local_test.dart` 属于明确的公开排除项。公开快照检查覆盖 153 个跟踪路径并通过。

## I6-I8 验收证据

| 子项 | 状态 | 源码和测试证据 | CI 证据 / 缺口 |
| --- | --- | --- | --- |
| I6 红果缓存时间和状态 | 已证实 | `hongguo_feed.dart` 缓存 `updatedAt`；`hongguo_home.dart` 显示更新时间、加载/失败/重试状态；对应 feed/home 测试覆盖 | run `50341089344` offline tests 和 golden 复测通过 |
| I6 稳定焦点与详情返回 | 已证实 | `hongguo_home.dart` 按稳定 ID 还原焦点；`hongguo_home_test.dart`、`hongguo_widget_test.dart` 覆盖排序变化、移除卡片和详情返回 | 同上 |
| I7 seek/speed 协议和校验 | 已证实 | `remote.dart` 校验 generation、seek 范围和支持倍速；`lounge_remote.dart` 对接 Playback；`remote_test.dart` 覆盖旧 generation 和非法值 | 同一运行 format、analyze、offline tests、Windows 作业通过 |
| I7 状态反馈和手机网页 | 已证实 | 远控快退、快进、倍速控件和 speed/saveError/temporaryNotice 状态；remote/playback 测试覆盖 | 公开 CI 远程搜索和 Windows 作业通过 |
| I8 无障碍语义 | 已证实 | 播放位置语义、分集标签、发现卡片标签、红果 live region 单节点；`hongguo_home_test.dart` 明确启用 semantics 并在 finally 释放 | offline tests 通过 |
| I8 焦点和 21 张 golden | 已证实 | 视觉 fixture 三档尺寸，覆盖本地/红果首页、加载、失败、详情和无试看 | 21 张 PNG 未改；golden compare step 通过 |

测试文件中可见覆盖量包括 `hongguo_feed_test.dart` 11 项、`hongguo_home_test.dart` 12 项、`hongguo_widget_test.dart` 8 项、`remote_test.dart` 11 项、`playback_test.dart` 43 项。实际 CI 跑的是全量测试套件，不是仅跑这些定向测试。

## CI 和构建产物

### 最新公开 CI

运行 `50341089344`，提交 `8ebc78238d98d79a0cc2c875a55418ab4f3ae8e7`，结论 success。

- Ubuntu：Flutter 依赖校验、Dart format、analyze、公开边界、全量 offline tests、21 张 golden compare、远程搜索、Android arm/arm64 APK 构建全部通过。
- Windows：依赖校验、catalog/bootstrap 测试、Windows x64 release 构建、Windows 播放器 exercise 全部通过。
- `verify-release-pair`：artifact 下载、提交身份和完整文件哈希校验通过。
- 工作流本次没有启用 live 输入，所以该运行不证明实时红果源和外网播放路径当前可用。

### 最新私有 CI

运行 `50330847986` 对应 `eea4a7f`。GitHub annotations 明确显示账户付款失败或 spending limit 需要提高，Ubuntu 和 Windows jobs 均在启动前失败，release-pair 被跳过。它不能证明该提交在私有 runner 上通过或失败。

### 本地旧产物

- 根目录两个 APK（标注 0.43.111）和两个 EXE（0.29.63、0.29.64）最后修改于 2026-12-13。它们没有当前提交/run manifest，因此不能当作 I6-I8 当前构建产物。
- `dist` 有 10 个历史目录，包含 CI artifacts、格式化结果和视觉材料。可读取 manifest 的发布目录对应 2026-12-15 到 2026-12-17 的旧提交/run，其中包括 `49980850463`、`50027427259`、`49615152589`、`49533202642`，不是最新 I6-I8 提交。
- 最新交付证据应以公开运行 `50341089344` 的 artifacts 和 manifest 为准。

## 工作区和公开边界

- 私有工作区有未跟踪的 `.agents`、`.codex`、`.trellis`、`AGENTS.md` 和技术分析报告。它们不在公开 staging 中。
- `.toolchain` 包含多轮历史 CI 日志、补丁、探测脚本、截图和缓存材料。`dist` 存放旧 CI artifacts。两处都不是当前源码交付的一部分。
- `check_public_snapshot.py` 对公开 staging 的 153 个跟踪文件检查通过。公开 staging 只包含 `.github`、`app`、README 和基础 Git 文件。
- 根目录历史 APK/EXE 属于本地文件，不属于当前公开镜像。没有证据表明它们泄漏到公开仓库。
- 本轮没有删除或移动文件。上述历史文件是否清理应作为单独清理任务。

## 未验收事项和风险

1. 私有 CI 仍被账户账务/支出限制阻塞，需限制解除后重新触发。
2. Android、鸿蒙和本机 Windows 实机交互没有由 CI 证明。
3. 本轮公开成功运行没有执行 live source 检查，不能据此推断红果服务端当前实时响应。
4. 根目录历史 APK/EXE 没有当前提交 provenance，应避免误发为当前版本。
5. 本地 `main` 对私有远端领先的三笔审查文档提交尚未推送。本轮没有推送权限需求，也没有修改远端。

## 本地验证

- `check_public_snapshot.py`：通过，153 个跟踪文件。
- `verify_delivery.py --private-root . --public-root <public-stage>`：通过，公开排除项以外无文件差异。
- 私有和公开 `source_tree_sha256`：一致。
- `node app/tool/check_remote_search.mjs`：通过 8 个标题、8 个首字母、分类和分集。
- `python -m compileall -q app/tool`：通过。
- `git diff --check`：通过。
