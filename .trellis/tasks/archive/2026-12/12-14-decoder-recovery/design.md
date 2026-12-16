# 设计

Playback 保留失败句柄，完成前共享同一 Future，超时仅结束等待。成功时清除句柄。

改动限于playback.dart 和 playback_test.dart。沿用现有素材和接口，不引入运行时依赖。出现回归时单独撤回本阶段改动，保留个人片库。
