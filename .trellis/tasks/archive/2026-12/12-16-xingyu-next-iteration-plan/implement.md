# 执行计划

## 当前状态

- I1 已在 `5838a5d`、`53c8ec6`、`b7299b5` 完成并推送。
- 私有 CI 因账户 Actions 配额阻断，待额度恢复后重跑。公开镜像运行 `49751517673` 已通过离线和构建检查，但未启用 live 联网检查。
- I3 已在 `0292315` 完成，I2 已在 `ee98a52` 完成。后续测试修正已在 `f73b0fd` 公开快照和 `5878fe9` 私有主仓库收口。
- 公开镜像运行 `49838382938` 已通过格式、分析、离线测试、Android 双 ABI、Windows 发布包和 Windows 播放器检查。

## 批次顺序

1. I1 CI 验收。额度恢复后重跑 `b7299b5` 的完整 workflow。若失败，先区分账户、工具链、代码和 live 源问题，再决定是否开修复子批次。
2. I3 播放器和遥控。已完成并通过公开 CI 的离线测试和 Windows 播放器检查。
3. I2 视觉还原。已完成并通过公开 CI 的格式、分析和 widget 测试。不得改变在线源、播放协议、ValueKey 和遥控协议。
4. I4 设备与发布。更新 Windows 默认红果冷启动脚本，运行 CI，下载产物并执行 release manifest 检查。设备可用后另开设备验收子任务。

## 每批开始前

- 读取 backend 和 frontend 质量规范。
- 记录受影响文件和当前基线 SHA。
- 为跨模块批次建立实现和检查上下文，保持临时片库隔离。

## 每批验证

执行 `git diff --check`、`node app/tool/check_remote_search.mjs`、Dart format、Flutter analyze 和 Flutter test。Windows 和交付批次继续通过 CI 执行，不在本机安装工具链。I1 验收和 I4 发布必须记录 workflow run、job、提交 SHA、产物哈希。联网批次必须包含 live，核对 Windows 播放日志、红果范围、暂停时钟和精确剧集进度。

## 风险文件

- I1：app/lib/catalog.dart、app/lib/playback.dart、app/test/catalog_test.dart、app/test/playback_test.dart。
- I2：app/lib/discover.dart、app/lib/screens.dart、app/lib/main.dart 和首页、详情 widget 测试。
- I3：app/lib/playback.dart、app/lib/screens.dart、app/lib/remote.dart、app/remote_web/index.html。
- I4：.github/workflows/build.yml、app/tool/check_release.py 和 .toolchain 验收脚本。

## 提交和回滚

- 每批保持一个可回滚的逻辑提交，提交前执行 Trellis 全范围检查。
- 任何 CI 必需修正必须留在同批，不能放宽测试或跳过失败步骤。
- 实施前再次确认提交分组，实施后再归档任务和记录证据。

## 外部阻断后的恢复动作

Actions 配额重置或账户预算恢复后，重跑私有主仓库当前 HEAD。公开 CI 已证明前三批的非 live 构建链路。红果 live 详情页当前返回空壳/脚本页面，导致首集试看范围检查失败，需要单独做源兼容性研究后再纳入 I4 候选门槛。
