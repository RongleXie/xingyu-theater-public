# 实施与验收顺序

## 1. 先固定失败行为

- 将 `dist/review-22588aa/current_review_22588aa_test.dart` 中的三个相关场景转成正式测试，不引用 `app/build` 下临时文件。
- 增加两个 `Library` 实例并发启动会话、旧会话迟到写入、重复 set 状态和版本 1 schema 迁移测试。
- 验证新测试在修复前会失败，避免只测实现自身的假阳性。

## 2. 修复持久化与会话合同

- 在 `catalog.dart` 为 `load()` 增加跨进程锁，并抽出不会重复加锁的内部快照读取/保存路径。
- 实现 schema 1 到 2 的无损迁移、schema 2 校验和原子保存。
- 增加显式集合状态 set API。保持 toggle API 行为可预测并补充其合同测试。
- 增加原子开始播放会话和带会话序号的进度保存，拒绝旧会话迟到写入。

## 3. 接入 Playback 与 UI

- `Playback.select` 在加载播放器之前取得最新进度与会话序号。
- 播放、暂停、seek、切集、退出、Dispose 进度保存均传入当前会话序号；旧会话被拒时不将陈旧数据加入 IO 重试队列。
- UI 按当前可见状态构造明确目标值，收藏/追剧/预约重复提交同一目标不会反向切换。
- 在 `Playback` fake library 中实现会话 API，确保单元测试不会读写真实临时文件之外的路径。

## 4. 回归检查

在 `app` 目录按顺序执行：

```powershell
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

还需运行 Windows 隔离区写入探针或等价正式回归，检查多隔离区并发与文件替换。若本机没有既有 Flutter 可执行环境，则不安装组件，记录定位结果并通过现有 CI 运行同一命令集。CI 若无法触发或产物缺失，任务不得标为通过。

## 5. 复核和回退点

- 复核 app 启动时片库加载、新旧 schema、详情页状态显示、播放恢复和远程状态的交叉路径。
- 核对所有 `saveProgress` 调用点均使用正确合同。
- 任何数据迁移差异或用户文件被改写的失败用例出现时，回退 schema 变更并先补足迁移研究。
- 不改 `.toolchain`、原始样本、签名或远程配置。
