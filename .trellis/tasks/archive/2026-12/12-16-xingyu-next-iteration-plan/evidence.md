# I1 实施证据

## 范围

I1 覆盖 R1、R2、R3：播放会话所有权、跨集进度顺序和迟到原生时钟。

## 已完成

- Library.beginProgressSession 在播放后端成功初始化后才被调用，初始化失败会释放后端并保留其他窗口的会话。
- 进度会话开始时把实际打开的剧集移到进度顺序末尾。旧集失败写入的重试使用 preserveOrder，不会把旧集重新变成最近观看剧集。
- 主动 seek 建立时钟屏障，暂停、退出和重启读取时拒绝跳高的迟到旧样本。屏障在换集和自然结束时重置。
- 新增失败初始化、旧集保序、迟到时钟跨暂停/退出/重启回归，以及内存片库重试顺序断言。

## 提交

- 5838a5d fix: preserve playback ownership and progress order [live]
- 53c8ec6 fix: preserve temporary progress order on retry [live]

## 本地验证

- git diff --check 通过。
- node app/tool/check_remote_search.mjs 通过，覆盖 8 部剧名、首字母、题材和分集。
- 本机没有 Flutter/Dart SDK，未执行格式、分析和 Flutter 测试。

## CI 阻断

私有 Actions 运行 49683883369 在两个 job 启动前失败，重跑仍失败。GitHub check annotation 明确显示：账户付款失败或 spending limit 需要提高。两个 job 均没有 steps，因此没有代码级失败日志。恢复仓库 Actions 计费后，需要对 53c8ec6 重新运行 Linux 格式、分析、离线测试和 Windows 流程。

## 暂缓风险

I1 的 seek 屏障在暂停时保持保守策略，直到收到目标附近的有效时钟、换集或自然结束。它优先保护显式回退点，异常原生事件顺序下可能延迟接受真实前进样本。I2–I4 尚未开始。
