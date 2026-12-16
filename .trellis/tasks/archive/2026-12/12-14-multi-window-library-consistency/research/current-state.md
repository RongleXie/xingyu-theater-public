# 当前状态与复现证据

## 基线

- 源码基线 `22588aada3deeb3f0bb1d3ba9d4adbc01c2345e2`。
- 最近可核对 Actions 为 `49121373933`，Android 与 Windows job 成功。APK 已构建及验签，Android 真机尚未测试。
- 用户澄清 `192.168.1.7:42315` 是 HarmonyOS 远程地址，Android 实机验证暂不进行。本任务不会尝试访问该地址。

## 已失败探针

`dist/review-22588aa/current_review_22588aa_test.dart` 对当前提交运行的结果收集于 `dist/review-22588aa/edge-cases.log`。三个相关结果如下：

1. 释放失败后的播放重试仍处于 `failed`，播放后端队列未消费。该问题拆至 P2 播放器释放恢复任务。
2. A 和 B 分别执行同一“添加收藏”意图后，最终集合为空。`_save` 读取最新磁盘状态后仍执行 toggle，所以 B 反转了 A 的结果。
3. 已运行的 B 在 A 写入 12 秒进度后打开同一剧集，仍从 0 秒开始，随后可能以陈旧播放器状态保存。

## 相关实现

- `app/lib/catalog.dart` 的 `Library.load()` 目前仅进入进程内队列。`_save()` 使用路径队列和独立 `.lock` 文件，重读并合并后原子替换。
- 同文件的集合操作只有 toggle，没有表达“设置为已收藏”的 API。
- `app/lib/playback.dart` 的 `select()` 使用 `_library.progress[e.id]`，来源是当前实例上次加载的快照。
- 正式现有测试验证同进程并发合并和新实例恢复，但未覆盖活跃实例刷新或跨会话迟到写入。

## 长列表基线

独立测试 `dist/review-22588aa/list_review_22588aa_test.dart` 中的 3、79、1000 集页面均构建通过，1000 集测试中选集渲染约 10.4 秒且全部 1000 个 widget 一次构建。该问题作为后续 P3，不扩大到当前任务。
