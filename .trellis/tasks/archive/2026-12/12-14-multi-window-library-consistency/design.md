# 技术设计

## 边界与数据流

用户动作从 `screens.dart` 的可见选中状态进入 `main.dart`，以明确的目标布尔值调用 `Library`。`Library` 按绝对文件路径排队，在独立 `.lock` 文件上取得独占锁，重读最新 snapshot，合并单项修改，写临时文件并原子替换，最后发布新状态。

播放选择在旧会话完成必要进度保存并释放后调用 `Library.beginProgressSession(episodeId)`。该操作在同一文件锁内取得最新快照、分配新的单调会话序号并返回序号与当前进度。`Playback` 用返回的进度初始化播放器。后续每次保存都附带该会话序号。磁盘上该剧集的当前序号不匹配时，写入被拒绝，旧窗口不会把新窗口进度倒退。

## 存储 schema 与迁移

将片库 schema 从版本 1 升至版本 2。保留既有 `preferences`、`history`、`following`、`favorites`、`reserved` 与秒数型 `progress`，新增全局单调 `progressSessionSequence` 和按剧集索引的 `progressSessionOwners`。版本 1 读取时先在内存补齐空会话元数据。首次成功写入时原子地保存为版本 2。

- 版本 1 转换必须保留所有可识别字段，不能在读取阶段提前改写文件。
- 版本 2 必须验证序号类型、非负值及剧集标识。
- 高版本继续抛出 `NewerLibraryVersion`，坏数据失败时保留原文件。
- 旧版应用面对版本 2 时拒绝修改，防止未知字段被旧序列化器删除。

## API 与状态合同

- `load()` 持有共享的跨进程文件锁后读取，再发布快照。读与写都使用既有同路径异步队列，避免同一进程排队冲突。
- 为集合类状态增加显式 set API，例如 `setFavorite(id, selected)`、`setFollowing(id, selected)` 和 `setReservation(id, selected)`。现有 `toggle*` 可保留给确实要求反转当前磁盘值的调用，界面改用 set API。
- `beginProgressSession(id)` 返回 `{revision, seconds}`。它只更新该剧集会话所有者，不重置已保存秒数。
- `saveProgressForSession(id, seconds, revision)` 在锁内验证所有者。成功返回已保存状态，陈旧序号返回 `false` 并同步最新 snapshot，不触碰磁盘。普通的无会话写入 API 不得用于 `Playback`。
- 进度写入被拒绝时，`Playback` 清除该条已过期的待写快照并在非致命状态中告知用户由其他窗口接管。重新打开剧集会创建新会话并继续当前磁盘进度。

## 并发与失败处理

每个读、迁移和状态修改操作遵循同一顺序，即先取进程内队列，再打开独立锁文件并加锁，再读取最新 JSON，构造新状态，原子替换，发布状态，最后在 `finally` 中释放锁。不得在已持锁路径中调用会再次加锁的公开 `load()`。

写临时文件或替换失败时保留原文件和现有内存快照。陈旧会话拒写是有意的结果，不作为磁盘错误重试。真正的 IO 错误继续沿用现有异常显示与待重试进度机制。

## 回滚策略

代码回滚到旧应用时，版本 2 文件受旧版的高版本保护而只读。若需要回滚应用，必须在支持 schema 2 的版本中先通过受测迁移工具降级副本。当前阶段不提供自动降级或删除用户数据的流程。

## 预期改动边界

- `app/lib/catalog.dart` 定义迁移、读写锁、显式集合操作和会话进度合同。
- `app/lib/playback.dart` 在选择及进度保存时使用会话合同。
- `app/lib/main.dart`、`app/lib/screens.dart` 传递明确的集合目标状态。
- `app/test/catalog_test.dart`、`app/test/playback_test.dart` 覆盖跨窗口、迁移和陈旧会话。
- `.trellis/spec/backend/quality-guidelines.md` 与 `.trellis/spec/frontend/quality-guidelines.md` 记录验证后的持久化和播放使用规则。
