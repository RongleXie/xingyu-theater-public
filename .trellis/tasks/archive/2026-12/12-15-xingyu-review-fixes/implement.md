# 星屿剧场八项审查问题修复与双端回归 · 实施顺序

1. 依次激活 A、B、C。A 先稳定播放接口，C 最后接入。每组按项目规范实施并做独立复查。
2. 检查 git diff --check 和受影响文件。按项目流程提交本轮代码，使用既有私有 CI 的 [live] 模式。
3. 在 app 中检查 flutter pub get --enforce-lockfile、dart format --output=none --set-exit-if-changed lib test integration_test、flutter analyze --no-pub、flutter test --no-pub。Windows 执行原生播放、存储锁和发行包验证，核对两来源。
4. 用 gh run view 核对运行 SHA、失败与跳过项，按运行号核验新版双平台清单和散列，检查 A 至 C 对应证据后再归档。
