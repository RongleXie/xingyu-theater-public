# 红果试看故障区分与回归 · 实施顺序

1. 检查 app/integration_test/stream_test.dart 和 app/tool/live_hongguo_test.dart，增加离线证明上游可重试、原生失败不可掩盖、进度不串集的用例。
2. 验证暂停时钟、同集进度、详情和榜单返回。保留每个候选的日志和样本上限。
3. 在 Windows CI 运行 flutter test --no-pub tool/live_hongguo_test.dart 与 flutter test --no-pub -d windows integration_test/stream_test.dart。按实际样本核对详细日志。
