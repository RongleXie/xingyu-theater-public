# 实施

1. 核对 P1 与父任务基线，检查playback.dart 和 playback_test.dart。
2. Playback 保留失败句柄，完成前共享同一 Future，超时仅结束等待。成功时清除句柄。
3. 验证延迟释放、连续切集、失败再试、持续失败及关闭重开只创建一个有效后端。
4. 在 app 执行 dart format、flutter analyze --no-pub、flutter test --no-pub，检查交叉影响并记录结果。
