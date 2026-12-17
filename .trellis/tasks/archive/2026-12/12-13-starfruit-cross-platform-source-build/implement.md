# Ordered source-build plan

## Phase gate

The user requested implementation using Trellis. Track changes against the reviewed PRD, design and acceptance evidence. Use official SDK distributions and request the actual installation approval where required. Do not count missing tools as build success. Preserve all competitor sample files as immutable, excluded analysis inputs.

## Phase 1. Authentic Flutter workspace and toolchain

1. Recheck all three input SHA-256. Create an isolated tracked source root; exclude samples, caches and credentials.
2. Identify and obtain a verified official pinned Flutter revision, compatible JDK, Android command line/platform/API 24/build-tools/adb, Visual Studio C++ desktop workload/Windows SDK, CMake and Ninja. Record true host diagnostics and SDK versions.
3. Generate a standard Android/Windows Flutter workspace with an independent product and reverse-DNS application ID and app version. Check in lockfile, Gradle wrapper, format/analyze/test configuration and CI instructions.
4. Run locked fresh dependency resolution, flutter analyze and flutter test. Build baseline Android ARM32/ARM64 release APKs and Windows x64 release on the proper hosts. Inspect actual packages and launch target smoke tests. Continue source only where possible if a platform is blocked; mark blocked platform unverified.

## Phase 2. Shared offline domain and TV UX

1. Implement and test stable Series/Episode/RankingBoard/Favorites/Reservation/Progress/PlaybackGeneration models, schema validation and migration.
2. Create original self-owned fixtures and deterministic fixture repository. Test Chinese search, empty/malformed catalog and safe error states.
3. Implement home, rankings, search, detail, episode picker, favorites, reservations and player overlay; support D-pad/keyboard/enter/back/scroll/visible focus, and return focus.
4. Persist library and playback progress; test across app restart. Run offline app without external service, widget and focus tests in desktop and TV environment.

## Phase 3. Real Android and Windows players

1. Implement PlaybackBackend with shared PlaybackController and generation protection for old callbacks, pause/seek/change/progress/disposal/errors.
2. Integrate supported Media3 plugin with Android API24. Independently build/install/test ARM32 and ARM64 output. Check surface, audio and player lifecycle behavior.
3. Integrate supported Media Foundation Windows plugin via Flutter CMake runner. Validate startup, DLLs, plugin init and VC runtime on clean supported Windows x64.
4. Supply authorized/self-produced local MP4 and hashes. Exercise play, pause, seek, change episode, restore, stale callback, corrupt source, unsupported codec, termination and resume independently on all three required targets.

## Phase 4. Independent secure local phone remote

1. Define versioned JSON schema, command IDs/generation, short QR token, TTL, revocation, interface/origin, payload and client count limits before listener work.
2. Build opt-in TV LAN server and newly authored static phone UI; route all controls through the same PlaybackController as the local view.
3. Exercise both screens on one authorized LAN. Test invalid/expired/replayed token, unauthorized origin, malformed/oversized message, rate and client limits, stale command generation, refresh, reconnect, LAN changes and app shutdown. Keep listener disabled if these checks fail.

## Phase 5. Full audit and delivery

1. Run CI/build from pinned source and lockfiles with appropriate Android/Windows native hosts; inspect APK manifest/ABI/cert/hash and Windows DLL/runtime. Do not export or commit signing secrets.
2. Run all formatter/analyzer/unit/widget/integration tests and per-platform release builds, followed by actual target smoke and phone pairing tests. Record the actual results. Rerun after fixes.
3. Read all involved layer quality specs and update project conventions based on the actual source. Keep Trellis progress, journal and implementation evidence consistent.
4. Record exact sources, commands, artifacts, tested target OS/ABI, hashes and limitations. The user authorized pushing the original project and workflows to the new private GitHub repository. Exclude input binaries, reports, credentials and local state.

## Completion evidence

- [x] Locked project successfully built from original Flutter source; immutable sample hashes unchanged. See run 49085225533 for all three build outputs. Playback tracked separately.
- [x] Critical offline browsing, Chinese search, TV focus and persisted local state tested through Flutter unit and widget tests.
- [ ] Independently built ARM32 release APK and ARM64 release APK pass manifest/signature/hash checks and run on stated Android targets.
- [ ] Windows x64 release runner starts and plays the authorized media in a clean named target OS.
- [ ] All Android and Windows playback checks and phone LAN pairing/control/expiry/reconnect flows have runtime evidence.
- [ ] Automated and device evidence, environment limits, Trellis source-backed specs and journal accurately describe final work.

If a necessary target or SDK cannot be obtained, report it as an open build requirement; do not mark the entire source build complete.


## 界面返工
- [ ] 首页、榜单、新剧、找剧、收藏、预约与遥控入口，手机与 TV 一致组织。
- [ ] 竖版剧照、详情及选集层级、播放器操作区，验证小横屏与 1280×720。
- [ ] 复核 Windows 进度保存、原生播放、CI 构建，保留运行截图。
- [ ] 同版本原版截图对照。
