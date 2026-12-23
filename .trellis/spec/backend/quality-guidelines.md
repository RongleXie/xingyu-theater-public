# 局域网服务与持久化

app/lib/remote.dart 的 RemoteServer 只在用户选择局域网 IPv4 地址后启动。手机通过 GET / 获取页面，同源 JSON POST 使用 /v1/pair、/v1/state、/v1/command、/v1/revoke。二维码片段限一次，默认两分钟，单手机会话默认两小时。HTTP 无加密，仅限可信局域网。禁止在日志或文档中记录实际配对码和会话值。

命令由 Lounge.command 交给本地播放器，按 generation 拒绝过时控制。变更协议时同时核对 remote_web/index.html、lib/remote.dart、lib/lounge_remote.dart、lib/main.dart 和 test/remote_test.dart。必须测试过期、撤销、错误来源、越界载荷和切集。回环地址测试不作为实体手机联调证明。

Library 对文件写入串行化，先写临时文件，替换成功后发布内存状态。变更 schema 必须补充旧版本迁移、格式异常、写失败恢复和重启测试。启动时隔离格式错误文件以保留原始数据。

## 片库并发和手机状态

- 触发范围为多窗口更新同一文件、读取新版本片库和远端播放状态变化。
- Library.load()、loadOrQuarantine() 和所有写入 使用文件绝对路径队列。写入独立的 .lock 文件锁覆盖重读、合并、临时文件替换和发布，finally 关闭句柄。
- /v1/state 与 /v1/command 返回的快照包含 generation、episode、playing、phase 和可空的 error。phase 取 idle、loading、playing、paused 或 failed。旧页面仍可读 playing。
- 新版本抛 NewerLibraryVersion 并保留文件。格式损坏走隔离路径。手机加载中禁用播放切换，失败时显示错误并能发 play 重试。401 清除配对，连续五次网络失败后提示重新扫码，恢复成功清零计数，离线断开只清除本机状态。
- 验证收藏与进度交错保存后重读两者均在，版本 1 首次写入迁移至版本 2，拒绝读写高于 2 的版本且原文不变。验证正常配对、短暂断网、离线断开、过期和重连上限。设备与回环测试分开记录。
- 错误示例为用旧窗口的内存快照覆盖最新文件。正确做法是在锁内从最新文件应用单项变更。只依据 playing 推断暂停会误报加载和失败，应优先解读 phase。

## 片库版本 2 与并发启动

- 播放器调用 beginProgressSession 读取最新秒数并在锁内登记递增序号。saveProgressForSession 和重试均传回原序号，旧序号返回 false，刷新快照，提示用户重新打开剧集。禁止在旧会话重试时申请新序号覆盖当前会话。
- UI 提交 setFavorite、setFollowing 和 setReservation 的显式目标值。两个过期快照重复添加应保留一个成员。Windows 测试同时覆盖独立隔离区和多窗口交错操作。
- load 保留解析异常。仅启动入口调用 loadOrQuarantine，在同一锁内诊断、隔离损坏文件并发布空快照。高版本文件原位保留。检查并发启动只隔离一次、恢复后的有效文件不会被移动、较新版本禁止读写且无副本。

## 在线目录与媒体解析

- 适用范围为目录刷新、详情、选集和重试。
- OnlineSource.load() 返回合集，resolve(Episode) 返回 Uri。HongguoSource.rank(slug) 返回卡片，detail(seriesId) 返回 Drama，resolve 仅接受 hg-剧号-1。
- Blender 要求本地公开的指定频道、CC BY、UUID、已发布及 HTTPS MP4。红果要求官网结构化元数据、同剧第一集和显式同源公开 MP4。元数据每次最多 2 MiB、时限 12 秒。进度 schema 2 不存链接。
- 不支持的榜单、剧号错配和跨源媒体均拒绝。空榜可展示。超时可重试，旧请求不得产生新播放器或占用进度。
- 正例为详情列出 3 条且全剧 79 集，按 3 条展示。空榜无卡片。缺少 contentUrl 时不生成地址。
- 运行 online_test、hongguo_test、playback_test 和两个 tool/live_* 测试。实时检查 206、4096 字节及 ftyp，另验原生走时。
- 禁止按总集数生成媒体路径。只解析当前官网明确给出的链接。手机仅发送标识和展示元数据，命令服务端时限 55 秒，浏览器 58 秒。

## Shared Hongguo feed and cache

1. Scope. One HongguoFeed per Lounge shares ranking data across home, tabs, search and the dedicated panel.
2. Signatures. Use start(), load(slug), loadAll(), retryFailed(), setLocalOnly(bool), remember(card) and flush().
3. Contract. Library v2 defaults localOnly to false. Use hg-<series> for personal records and hg-<series>-1 for preview progress. Store version 1 boards with updatedAt in milliseconds, cards and separate remembered metadata in library.json.hongguo.json. Only IDs, titles and approved posters belong in card summaries.
4. Validation. Limit concurrent board requests to three, coalesce identical slugs and ignore retired completions. Preserve a newer cache, skip disk writes for temporary profiles and tolerate missing or damaged cache files. Only explicit upstream unavailability allows skipping a live candidate.
5. Cases. Display cached data while refreshing. Retry only failed boards. Fail native checks on malformed or mismatched metadata, unexpected errors and decoder failures.
6. Tests. Check hongguo_feed_test.dart, catalog_test.dart and preview_probe_test.dart for persistence, cancellation, concurrency and error classification.
7. Pitfall. A cached board still needs a fresh request. Mark loaded only on success in the current session. Never create placeholder episodes or persist resolved media URLs.

## Hongguo discovery

1. Scope. Public ranking requests and direct series lookup share the same identity checks.
2. Signatures. parseHongguoId(String) returns String? and hongguoDetailUri(String) builds a Uri. loadHongguoRanks(HongguoSource, {HongguoRanks? retry}) returns Future<HongguoRanks>.
3. Contract. Keep series IDs as decimal strings with 1 to 20 digits and no leading zero. Only accept those IDs or the exact official HTTPS detail URL. Use fixed rank order and three workers per aggregate lookup. Deduplicate by series ID. Keep successful empty lists in bySlug.
4. Validation. Invalid input triggers zero fetches. On partial failure keep successful results and retry only failed slugs. On a verified series with no valid episode throw HongguoNoEpisodes with title, summary and optional poster. Malformed or mismatched metadata stays a format error.
5. Cases. A series on two lists appears once. An empty list counts as loaded. Foreign URLs never reach the request layer.
6. Tests. Run hongguo_test.dart for validation and order, then tool/live_hongguo_test.dart for eight lists, identity and media range. Counts may change.
7. Common mistake. Merging by response arrival makes cards jump between loads. Iterate hongguoRanks.keys after collecting the responses.

## 启动时个人片库不可写

1. 适用范围为 _BootstrapState.load 中的目录定位与个人片库初始化。目录资源和遥控网页加载错误仍显示对应重试按钮。
2. 接口为 Library(File file)、Future<String?> loadOrQuarantine() 和 static Future<Library> temporary({Library? source})。仅隔离成功时返回备份文件名，Lounge.storageNotice 展示文件名和恢复提示，隐藏个人目录路径。
3. Windows 从 %APPDATA% 下的 studio.xingyu/星屿剧场/library.json 读取。启动独占锁第一次失败后每 100 ms 重试，最多重试 20 次。临时片库以独立快照为队列键，不保留文件路径。日志仅含异常类型与系统错误码。
4. PathNotFoundException 读取时视作空片库。其他 FileSystemException 允许只读尝试一次。NewerLibraryVersion 直接进入空临时片库并提示升级。损坏文件只有在持锁时才可隔离，隔离失败时原文保留。
5. 正常可写时 v1 首次保存升级到 v2。无文件时进入空片库。无法打开锁文件时保留可读取的收藏，首页提示改动仅在当前窗口有效，播放与遥控隐藏提示。
6. flutter test --no-pub test/catalog_test.dart test/bootstrap_test.dart 覆盖版本、启动、损坏隔离、权限恢复后无回写和旧播放序号拒绝。Windows 发行包用 python tool/check_release.py 验证空目录与 v1 两次走时、历史和进度保留。
7. 错误做法是解锁后复用可写实例，可能覆盖有效数据。正确做法是 final temporary = await Library.temporary(source: library); 并释放原实例，重启再尝试磁盘存储。

## Concurrent profile changes

1. Scope. Two windows may open the same episode or edit unrelated settings while the file lock is busy.
2. Signatures. `beginProgressSession(String episodeId, {bool Function()? isCurrent})` returns `Future<ProgressSession>`. `savePreferences({int? columns, double? gap, bool? backdrop, bool? autoNext})` accepts changed fields.
3. Contract. Check the selection after reading under lock and again before renaming the flushed temporary file. Apply preference changes to the latest locked snapshot.
4. Errors. A cancelled request throws ProgressSessionCancelled. The player ignores it without claiming a temporary owner. File errors still use storage recovery.
5. Cases. A valid selection supersedes a previous owner. Cancellation preserves the previous revision. Changing columns in a stale window preserves a newer autoNext value.
6. Tests. catalog_test.dart checks owner, sequence, temporary file cleanup and field merging. bootstrap_test.dart compares backup bytes, checks the notification and verifies a subsequent normal restart.
7. Common mistake. A generation check after awaiting a committed write is too late. Validate the request inside the locked transaction.

## Runtime storage failures and normal Windows exit

1. Scope. A profile can become unwritable after a successful launch. Treat progress session creation as a write.
2. Signatures. libraryFailureMessage(FileSystemException), Library.flush(), Playback.temporaryNotice and didRequestAppExit() link the file queue with the active window.
3. Contracts. Keep disk revisions and temporary revisions in separate stores. An episode using temporary progress stays detached for this window. Await the queue tail and player.close together within five seconds. Stop accepting local and remote selections during exit.
4. Validation. Retry nonblocking contention up to 20 times at 100 ms intervals. Windows 32/33 indicate sharing or lock conflicts, 5 indicates access denied. Display operation and code without private paths. Never replay a protected mutation after timeout.
5. Cases. A short lock wait recovers, persistent contention keeps playback available, and a newer schema remains protected. A pending save for a disk owner retains its original revision for retry.
6. Tests. Exercise catalog, playback, bootstrap and widget suites. Run tool/check_release.py on Windows against two disposable profiles. Close between five-second saves, then require a new process, newer revision and advancing time consistent with resume.
7. Common mistake. A pre-existing checkpoint cannot prove resume. Compare advancement against elapsed time and verify the final saved checkpoint after the first process exits.
8. Windows 主窗口收到 WM_CLOSE 后经 studio.xingyu/prepare_exit 请求 Dart 保存。输入法可能创建额外的顶层窗口，导致 Flutter 默认的最后窗口判断跳过退出通知。复用同一个退出 Future，收到答复后投递 WM_APP + 42 再销毁窗口。原生窗口以 6 秒定时器兜底，Dart 等待上限为 5 秒。验收时需在本地输入法环境和 CI 分别使用打包后的原生窗口，单独替换 app.so 无法验证此路径。

## Download metadata lock and resume

1. Scope. DownloadStore writes may overlap pause, profile cleanup or a restarted process.
2. Contract. Create the parent directory immediately before opening downloads.json.lock. Keep the partial file at <filePath>.part while a pause is requested, and abort only after a flushed response chunk has had a short opportunity to update the persisted byte count.
3. Validation. A paused transfer must leave a resumable partial file, the next request must send Range: bytes=<offset>-, and a missing metadata directory must be recreated without losing the job.
4. Tests. Cover HTTP pause, resume, path validation and two store instances in test/download_store_test.dart. Treat a missing lock parent as a storage race, not as permission to discard the job.
5. Common mistake. Opening the lock once before a profile cleanup can race with directory removal and leave the transfer waiting forever. Recreate the parent directly before opening the lock and preserve the .part file.

## Profile proxy settings

1. Store proxy mode, endpoint and optional Basic credentials in the active profile's library preferences. Construct Hongguo, Blender and download clients from the same profile settings at startup.
2. Manual proxy input must validate the host and port. Invalid persisted manual settings fail the request and must not fall through to direct or environment proxy access.
3. Keep proxy settings out of library exports, diagnostics and public fixtures. The local profile library remains the only persistence location. The settings screen explains that changes take effect after restart.
4. Test restart persistence and export isolation in catalog tests. Test that downloads reach the configured local proxy and that invalid settings send no direct request in download-store tests.

## Playback ownership after initialization and explicit seeks

1. Scope. Playback.select, Library.beginProgressSession, queued progress repair and native clock callbacks that overlap a window change.
2. Contract. Do not register a disk progress owner until the selected backend initializes successfully. A failed initialization must release the backend and leave the previous owner writable. Starting a new episode moves that episode's existing progress key to the end of the ordered progress map.
3. Repair. A retry for an older episode carries preserveOrder: true through saveProgressForSession, so it updates seconds without moving the key. Temporary and disk retries use the same rule.
4. Clock validation. An explicit seek stores a target and timestamp. While the barrier is active, reject samples below the target or above the target plus elapsed playback time. Paused playback keeps the narrow target window. Reset the barrier on a new episode and natural completion.
5. Tests. Cover failed initialization with another window's owner, cross-episode repair and restart order, delayed high samples after a backward seek, pause and close persistence, and temporary-library retry mode.
6. Common mistake. Claiming a session after initialize fails causes a window that never started to block the active viewer. Reordering the map on every repair makes an old episode become the default recent item.

## Hongguo following update snapshots

1. Scope. Track explicitly listed Hongguo episode numbers for titles in the active profile's following set. Store snapshots in the profile-scoped library.json.hongguo.json cache and never in a shared global file.
2. Identity. Use hg-<seriesId> as the stable title key. Accept only Hongguo details whose series ID and source match, and only episode IDs in canonical hg-<seriesId>-<episodeNumber> form with the same remote ID and source.
3. Baseline. The first successful refresh establishes the current listed episode numbers as the seen baseline. Later refreshes count only explicitly listed episode numbers above seenThrough. Do not synthesize episodes from numberOfEpisodes or summaries.
4. Persistence. Update snapshots through Library.updateHongguoCache so in-process queueing, cross-window locking, latest-file merge and atomic replacement remain in effect. Preserve last successful snapshots on network or upstream failure.
5. Refresh. Refresh when opening the following page or on explicit user action. Coalesce duplicate refreshes, cap detail requests at three workers, and retry only failed followed titles. Ignore stale results after switching source mode, disposal, or unfollowing the title.
6. Read state. Mark a snapshot seen only after a validated detail for a currently followed title opens. Remove the update record when a title is unfollowed.
7. Tests. Cover the initial baseline, later episode additions, failure retention, persistence after reopening the feed, profile isolation, unfollow cleanup, wrong-source and wrong-ID responses, duplicate refresh coalescing, concurrency cap, stale mode-switch completion and detail read behavior.
8. Common mistake. Do not treat every listed episode as new when an old profile first receives an update snapshot. Establish a successful baseline first.
