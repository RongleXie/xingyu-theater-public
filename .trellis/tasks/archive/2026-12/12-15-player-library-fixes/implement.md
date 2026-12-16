# 播放会话、片库写入与故障提示 · 实施顺序

1. 在 app/test 中补齐短锁取消、切集、正常接管、慢写与最终进度、偏好交错、备份提示和调速异常用例。
2. 修改 catalog.dart、playback.dart 和必要的界面调用端。验证异步完成时仍对应原选择，释放等待和临时保存不回退。
3. 在 app 运行 flutter test --no-pub test/catalog_test.dart test/bootstrap_test.dart test/playback_test.dart test/widget_test.dart。Windows 另验独立锁、空库和旧库跨进程续播。
