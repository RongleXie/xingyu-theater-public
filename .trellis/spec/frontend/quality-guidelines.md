# 客户端质量检查

## 边界

app/lib/catalog.dart 校验离线目录和本地存储。bootstrap.dart 负责加载，main.dart 协调界面和共享 Playback，lounge_remote.dart 对接 RemoteServer，search_panel.dart 管理搜索。app/lib/screens.dart 只通过同一 Playback 发起播放。选集键使用 ValueKey(e.id)，避免以显示标题作为持久化标识。

## 交互验收

详情、播放器和配对页各有独立 FocusScope。隐藏层排除焦点，关闭时恢复前一个节点。修改页面应运行 test/widget_test.dart，保持 Enter、左右、Escape 连续操作可用。在小尺寸横屏和 1280×720 检查内容溢出与滚动。

## 原生播放器

播放切换先保存旧进度并释放旧实例，异步完成后检查 generation。Windows 从可执行文件同级 data/flutter_assets 加载，Android 使用包内资产。单元测试的 PlaybackBackend 覆盖错误、生命周期和延迟回调。设备上的 integration_test/playback_test.dart 单独验证插件，必须记录设备、OS、架构和播放结果。

## 构建

在 app 目录按顺序运行 flutter pub get --enforce-lockfile、dart format --output=none --set-exit-if-changed lib test integration_test、flutter analyze --no-pub、flutter test --no-pub。同一目录只运行一份 Flutter 测试以免覆盖资源。修改最低 Dart 版本后须重新解析依赖，刷新 package_config.json 中的 languageVersion。

## 播放与测试文件的生命周期

- 适用范围为切集、退出、重挂 Theater 和 Windows CI 清理。
- Playback.select(Episode)、close() 和 retrySaves() 返回 Future<void>。同一个实例的连续切集等待同一释放任务，用 generation 忽略过时回调。保存错误在退出后仍可重试。
- Windows 的 XINGYU_TEST_NO_DISPLAY 仅 Debug 生效。CI 先执行 python tool/check_release.py，随后设为 1，再运行 flutter test -d windows integration_test/playback_test.dart。缺少输出或等待垂直同步失败时按 16 ms 节奏处理。
- 正常切集仅保留新播放器。释放失败或等待超过 15 秒时阻止新实例，显示错误。无输出时仍要推进时钟。播放状态从暂停变成播放时重置隐藏计时。
- 在隔离目录注入 Theater(libraryFile: file)。验证自然走时 1–3 秒，快进至 6–9 秒，切集后重挂应用并恢复。两次卸载后都从 Library.load() 读取 lantern-1 的进度。Release 必须保存两个递增检查点并正常退出。
- 错误示例为看到返回片库就删除目录，Windows 可能报告错误 32。正确做法是在卸载后等待同路径读操作排在写入和关闭锁之后，清理仍失败则测试失败。

## 长剧集、播放器和交付验收

- episode_grid.dart 与详情说明共用滚动视口，三列按需构建。使用 1264×681 视口检查 3、79、1000 集。千集首次挂载少于 100 个按钮，方向键及 Home、End 应滚动到可见焦点。首页同尺寸核对横幅、六列卡片和焦点，其他页面没有原图时不做还原度结论。
- 超时后仍等待同一个释放任务，支持重试的后端复用原句柄。原生 video_player 首次释放失败后第二次调用可能直接返回，必须缓存首次 Future，提示重启并阻止新建播放器。模拟首次失败、再次空返回和持续释放三种路径。
- Android 两种 ABI 核对包名、版本码、运行库、单签名及证书一致性。Windows 检查 x64 依赖、独立 Release 检查点和集成播放。两端均逐字节核对本次检出的目录、海报、媒体和网页，跨平台复核文本时区分 LF 与 CRLF。下载后核对 release-manifest.json 的提交、运行号、依赖锁与文件摘要。
- 保存进度不能被迟到的原生时钟回报拉低。复现用例为续播 6 秒后收到 5999 毫秒，暂停、退出仍应保留 6 秒。主动快退、重播和自然结束可以降低检查点。

## 在线入口与原生试看

- Production startup opens Hongguo discovery. The dedicated hongguoOpen and onlineOpen panels still require an explicit action.
- HongguoPanel.onPreview(Drama, Episode) 开始首集试看。goBack() 返回是否已处理详情返回。Playback.select 复用单一解码器。
- 试看保留榜单和详情，禁用下一集。完整分集由官网处理。Blender 合集才显示 CC BY 与来源。
- 榜单失败可重试，刷新时丢弃已过时的数据，无浏览器时可复制官网链接。
- 正例为播放后返回原详情，空榜显示空态，来源异常时禁止误播其他作品。
- 验证 hongguo_widget_test、online_widget_test，使用 [live] 在 Windows 实测网络切集、续播和红果试看。
- 不要以链接请求成功判定解码成功。必须看到原生时钟推进、暂停和落盘进度。

## Live region and widget fixture lifecycle

- A live status wrapper must expose one semantic node. Keep the spoken `label` on the outer `Semantics` and wrap decorative text, icons, layout containers and retry controls in `ExcludeSemantics`. This prevents `find.bySemanticsLabel` and assistive technology from receiving duplicate status nodes.
- A `Lounge` owns the `Library` passed to it and disposes that instance from its `State.dispose`. Widget tests that mount `Lounge` must not also register `addTearDown(library.dispose)`. Use a semantics handle only in tests that query semantics, and dispose it in a `finally` block so failed assertions cannot leak a `SemanticsHandle`.
- A green offline, analyze, golden and Windows run proves the application checks. An Android Gradle failure with HTTP 429 from Maven Central is an external dependency rate limit. Retry the same workflow before changing source or dependency versions.

### Example

```dart
Semantics(
  label: message,
  liveRegion: true,
  container: true,
  explicitChildNodes: true,
  child: ExcludeSemantics(child: statusLayout),
)
```

## Default discovery and explicit local mode

1. Scope. Production Theater enables shared rankings through Bootstrap. Lounge fixtures can opt in with enableHongguo.
2. Signatures. Theater(localOnly: true) and the Windows --local flag override the saved preference for one launch. Use HongguoDetails for a card outside the dedicated panel.
3. Contract. Fetch hot-drama at startup. Defer new-drama to new releases and remaining boards to user navigation. Keep local search results separate. Open details before checking the first episode and resolve it again on playback.
4. Errors. Keep a cached board on refresh failure. Offer retry and local titles on cold failure. A response arriving after a mode switch cannot navigate or open a decoder.
5. Cases. Persist a manual switch and allow switching back. A direct ID may refer to a title outside the rankings. Retain local records and keep the Blender entry independent.
6. Tests. Check hongguo_home_test.dart, hongguo_widget_test.dart and Windows stream_test.dart for cold launch, focus by series ID after reordering, preview, back, search and pause. Exercise local release storage with --local.
7. Pitfall. A numeric result index changes when a higher-priority board arrives. Resolve the card by series ID before restoring focus and use a nearby index only if it disappeared.

## Hongguo direct lookup and return navigation

1. Scope. Keep single-rank browsing as the default and load the combined catalog on demand.
2. Signatures. HongguoPanelState.goBack() restores the original query and focus. onPreview(Drama, Episode) remains restricted to the first episode.
3. Contract. hgDirectInput accepts a series ID or canonical detail URL. hgAllRanks filters a local snapshot, initially showing up to 24 matching cards.
4. Errors. Show failed ranking names with retry. A verified series without episodes offers hgOfficial and no preview. A failed preview gives a path back to the series page.
5. Cases. Valid direct lookup preserves the previous search. A mismatched or malformed link remains in the dialog. A missing episode list never enters Playback.
6. Tests. Run hongguo_widget_test.dart at 640×360 and 1280×720, playback_test.dart for missing media, then integration_test/stream_test.dart on Windows for playback and return.
7. Common mistake. A series total is metadata. Render only explicit same-series episode links, even when the total is higher.

## Playback controls and paired browsing

1. Scope. Playback actions may overlap slow profile writes, delayed speed changes or a directory refresh.
2. Signatures. Playback.pause(), seek(int) and changeSpeed(double) return Future<void>. speedPending and speedNotice describe the active decoder's speed request.
3. Contract. Limit the native command only. Coalesce writes to the latest pending position for the same session. Preserve explicit backward seeks, completion and the pending close checkpoint.
4. Errors. A slow disk must never trigger decoder teardown. A failed speed restore is visible. A delayed result updates only the matching generation and decoder.
5. Cases. Offline playback from a paired phone allows the first online result to merge. An active online selection retains its episode identifiers. Discard obsolete refreshes.
6. Tests. Hold writes for 16 seconds during seeks and pause. Verify the final checkpoint and that the decoder survives. Run `node tool/check_remote_search.mjs` in app and verify all eight titles, initials, spaced English and the empty state.
7. Common mistake. Deleting literal s from the index breaks ttfys and yqsg. Share the same whitespace normalization for the index and query.

## System media session and background playback

1. Scope. Share one `Playback` session with OS media controls and keep active audio playing when the app is hidden on supported platforms.
2. Boundary. `system_media_session.dart` owns platform integration. `Playback` remains the only owner of the episode, progress, decoder and command semantics. OS actions call back into that same `Playback` instance.
3. Platforms. Android and Windows use the system media session adapter. Other targets use `UnsupportedPlaybackMediaSession` and must report background audio as unavailable.
4. Lifecycle. Do not pause an already-playing supported session on `paused` or `hidden`. If a load completes after the app was backgrounded, clear autoplay and leave the session paused. Close and playback failure must release the OS session.
5. State. Publish metadata on episode changes and playback state after play, pause, seek, speed changes, completion and native state transitions. Avoid sending a platform update for every position tick.
6. Android. Restrict the foreground service to `mediaPlayback`. Keep playback permissions and the wake lock needed by background audio. Remove connected-device and Wi-Fi permissions when casting is not part of the Android build. Do not add a second audio-focus handler when the native player already owns focus.
7. Tests. Inject a fake `PlaybackMediaSession` to cover background continuation, autoplay suppression during load, OS command routing and teardown.

## Playback speed after a pause or episode change

1. Scope. Changing speed during pause or starting a decoder with a previous speed selection.
2. Signatures. `Playback.changeSpeed(double)`, `Playback.play()` and `Playback.select(Episode)` return `Future<void>`. The public `speed` reflects the confirmed rate.
3. Contract. Start a new decoder at 1x. Apply queued choices after play succeeds, with a separate deadline. Keep paused choices out of the controller cache until playback resumes.
4. Errors. On rejection call `await backend.setSpeed(_speed)` with the last confirmed rate. Show the failure, retain the decoder and allow another choice. A timeout keeps the request pending until completion or a generation change.
5. Cases. A supported rate survives switching episodes. A rejected restore leaves playback running. If play follows pause during an unconfirmed change, queue one resume until confirmation or rollback. A second pause or release cancels it. Ignore results for a released decoder.
6. Tests. In playback_test.dart simulate optimistic controller updates and deferred native rejection. Verify the rate, notice, pause and subsequent play, including delayed results beyond 15 seconds.
7. Pitfall. The controller can publish the requested rate before native confirmation. Track the confirmed value separately and reset the cached request on rejection.

## Live release checks

1. Scope. Run the offline suite on Linux and the release and live playback checks on Windows. Preserve the first failing step and the successful run and artifact IDs for each candidate commit.
2. Invocation. Use the Build theater workflow with live enabled or a push to main containing `[live]`. Run `flutter test --no-pub tool/live_hongguo_test.dart` and `flutter test --no-pub -d windows integration_test/stream_test.dart` separately.
3. Contract. Verify eight ranked lists and their ordered union. A bounded sample of up to five cards must yield a public first episode. Check HTTP 206, the first 4096 bytes and the MP4 header. Independently require native playback, pause, progress on disk, and return to the same results.
4. Error handling. Log each unavailable candidate and its failure stage. Exhaustion fails the test. A missing control on a valid preview page, an unexpected response shape or a failed assertion must fail the run. Only upstream unavailability permits trying another candidate. A page with no structured data at all (HongguoStructureError with unavailable=true from detail, resolve or rank) counts as unavailable; identity mismatches and malformed identified pages stay visible failures. Fail on native errors, including generic playback errors. Verify the clock stops while paused and the progress belongs to the exact preview episode.
5. Cases. Exercise a valid preview, a detail retry, and an official-only page. Keep local episodes usable after a failed refresh. Restore focus by stable ID when returning to a filtered list or episode grid.
6. Tests. Check home_layout_test.dart at 1264×681, 1280×720 and 1920×1080, viewing_path_test.dart, playback_test.dart and both live sources. For Blender, remount Theater with the same isolated file and check the first clock reading and subsequent advancement. Use check_release.py for cross-process local resume from empty and legacy profiles.
7. Pitfall. Waiting until playback reaches the saved second can pass after starting at zero. Bound the initial wait below the saved interval and require an advancing clock after restoration. The release helper waits six seconds after the Flutter view appears before sending keys. The bundled short fixture can complete soon after a near-end checkpoint and intentionally reset progress to zero, so the first process needs only one persisted checkpoint and the resumed process must be sampled before completion.

## Deterministic visual golden checks

1. Scope. Use this contract for UI changes that affect Lounge, discovery, Hongguo details, posters, focus or layout. The test runs in the pinned public Linux Flutter environment because the project does not require a local Flutter SDK.
2. Signatures. `test/visual_golden_test.dart` owns the state and file names. `test/support/visual_test_support.dart` loads bundled fonts, serves allowlisted poster bytes and checks decoded images. The workflow input `update_goldens` is false by default and only enables candidate generation.
3. Contract. Fix device pixel ratio and text scale to 1, use 1264×681, 1280×720 and 750×404, load NotoSansSC, MaShanZheng and MaterialIcons, and use temporary Library data with an in-memory Hongguo source. The poster client rejects every URL outside the explicit fixture map.
4. Validation and errors. Normal runs compare all expected PNGs with Flutter's pixel comparator. A missing baseline, unexpected poster request, blank decoded image or focus assertion fails the test. Loading states may contain no poster and must opt out of the nonblank poster assertion explicitly.
5. Cases. Cover local home, default Hongguo home, loading, failed refresh with local fallback, local details, Hongguo details with first preview and Hongguo details without preview.
6. Tests required. Generate candidates once in public CI, review every image and metadata record, then run the offline suite and the visual test twice without `update_goldens`. Preserve expected, actual and diff files from failed comparisons.
7. Wrong vs correct. Do not use live poster requests or sleep-based timing in a golden test. Use the allowlisted client, fixed frame pumps and explicit teardown so a network response or stale image cache cannot change the pixels.
8. Disk-backed fixtures. Create and seed temporary files inside `tester.runAsync`. If a widget consumes a restored feed or cache, warm that dependency before mounting and inject the warmed instance. Do not use real-time delay loops to wait for disk I/O.

## I1 playback and progress validation

- A playback session is claimed after backend initialization and before normal playback controls are exposed. Initialization errors release the backend and never replace another window's session.
- Explicit backward seeks create a progress barrier. Test delayed native values through pause, close and a fresh Library.load() before accepting the fix.
- Run catalog and playback suites together when changing the progress session contract. The in-memory playback library test double must accept optional preserveOrder and record it for retry assertions.

## Profile-scoped proxy routing

### 1. Scope / Trigger

Use this contract whenever a network request depends on the active profile's proxy settings. It covers source metadata, poster bytes, native media and downloads.

### 2. Signatures

- `ProxySettings` owns mode, host, port and optional Basic credentials.
- `fetchProxyImage(Uri, ProxySettings)` returns bounded poster bytes.
- `MediaProxyServer.open(Uri, Map<String, String>)` returns a loopback `MediaProxyRoute` for native playback.

### 3. Contracts

- `system` uses the platform environment, `direct` uses `DIRECT`, and `manual` uses `PROXY host:port`.
- Manual proxy credentials are supplied only through `HttpClient.authenticateProxy`.
- The media relay forwards source headers and native `Range` requests, and copies `206`, `Content-Range`, `Accept-Ranges`, length and content type response headers.
- A relay route is bound to one source URL and is closed with its playback backend.

### 4. Validation & Error Matrix

- Invalid manual host, port or credentials -> fail before opening a route or request.
- Non HTTP(S) poster/media URL -> visible request failure.
- Upstream or proxy failure -> visible poster/playback error, with no direct fallback.
- Closed or unknown relay token -> HTTP 404.

### 5. Good/Base/Bad Cases

- Good: profile proxy is applied to a Hongguo poster and a native `bytes=10-19` request returns the same `206` range.
- Base: system mode keeps the standard image provider and environment proxy behavior.
- Bad: a manual or direct caller uses `Image.network` or a raw `HttpClient` without the active profile settings.

### 6. Tests Required

- Poster fixture asserts proxy authentication, bounded bytes and redacted failure text.
- Media relay fixture asserts source headers, `Range`, `Content-Range`, response status and route disposal.
- Run `dart format`, `git diff --check`, Flutter analysis and the full Flutter suite in CI.

### 7. Wrong vs Correct

Wrong

```dart
Image.network(drama.posterUrl.toString());
```

Correct

```dart
ProxyImage(
  url: drama.posterUrl!,
  settings: library.preferences.proxySettings,
)
```

## Runtime diagnostics and update checks

### 1. Scope / Trigger

Use this contract when wiring crash evidence, update metadata, or remote operational verdicts into the Flutter app.

### 2. Signatures

- `Library.crashEvidenceFile` is profile-scoped and returns null for temporary libraries.
- `CrashEvidenceStore.record(Object, StackTrace, {String source})` stores redacted entries and returns a Future.
- `UpdateManifest.fromJson(String)` accepts an HTTPS URL and an optional 64-character SHA-256.
- `parseRemoteSwitch(String)` parses enabled, message and revision fields.

### 3. Contracts

- Install Flutter and platform error handlers against the current profile only, preserve and chain previous handlers, and restore them when Lounge is disposed.
- Error-evidence write failures must never replace or suppress the original app error handler.
- Serialize crash-evidence read/modify/write operations by absolute evidence path and hold a sibling lock file across the atomic rename.
- Network checks use the active profile proxy and expose status or failure in the UI. A metadata check reports version information. Platform installation remains a separate verified flow.
- Remote switch diagnostics remain read-only and preserve local playback.

### 4. Validation & Error Matrix

- Invalid or non-HTTPS update URL -> show validation failure before request.
- Update server non-200, malformed JSON, or invalid digest -> show a redacted failure and keep local use available.
- Remote switch non-200 or malformed verdict -> show a visible failure without changing profile data or playback.
- Crash evidence storage unavailable -> preserve default Flutter/platform error handling.

### 5. Good/Base/Bad Cases

- Good: concurrent records from two stores retain all entries up to the configured cap.
- Base: temporary library has no crash evidence file and still launches normally.
- Bad: update metadata validation is described as package installation, or a failed remote check prevents local playback.

### 6. Tests Required

- Crash evidence tests assert redaction, bounded retention, concurrent writers and read-after-write completeness.
- Widget tests assert update and remote diagnostics show HTTPS validation, loading, success and failure states.
- Run `dart format`, `flutter analyze --no-pub` and the full Flutter suite in public CI.

### 7. Wrong vs Correct

Wrong

```dart
await fetch();
setState(updateStatus);
```

Correct

```dart
final result = await fetch();
if (!context.mounted) return;
refreshDialog(() => status = result.label);
```
