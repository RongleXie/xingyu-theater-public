# 实施计划

## I4/I5 completion evidence

- Private commits `f5daed7`, `754353d`, `c002808`, `1014cef`, `d6bea15`, `7eabdf7`, `9abd6ff` contain the I5 restart flow, I4 source and release verification, and CI formatting corrections.
- Public run `50164542042` succeeded for formatting, analyze, offline tests, golden comparison, Android and Windows builds, Windows player, public snapshot validation and release-pair verification.
- Python release and source fingerprint tests passed locally. Dart runtime verification remains delegated to the public CI runner.

## 顺序

1. I4 统一私有和公开 workflow 的 golden 门控，恢复私有 Actions 后运行同提交完整构建。
2. I5 先补 Playback、Library 和 widget 回归，再实现续播提示、从头播放和继续观看入口。
3. I6 先补 HongguoFeed、详情返回和缓存状态测试，再调整发现页和搜索交互。
4. I7 先扩充 remote 协议测试和网页状态机，再加入进度拖动或倍速等命令。
5. I8 按状态逐项更新 golden，复核三档尺寸和焦点路径。
6. I9 下载候选产物，按设备矩阵执行并绑定记录。

## 每批验证

- `git diff --check`
- `node app/tool/check_remote_search.mjs`
- `dart format --output=none --set-exit-if-changed lib test integration_test`
- `flutter analyze --no-pub`
- `flutter test --no-pub`
- 公开 CI 普通 push 和需要时的 `live=true` workflow
- 对应 golden、manifest 和设备证据

## 风险控制

- I5 不改变媒体 URL 持久化边界。
- I6 不把官网总集数转换成虚构分集。
- I7 不放宽可信局域网、来源、会话和 generation 校验。
- I8 不用容差掩盖未解释的布局变化。
- I9 不把 CI 结果填写为 Android 或鸿蒙实机结果。

## 停止条件

本轮只完成规划。用户单独批准最新计划后，才创建实施子任务、启动 task.py start 或修改应用代码。
