# Environment and samples evidence

Inventory taken December 13, 2026. These are static facts and host diagnostics, not proof of new product build, playback or app execution.

## Host

- Windows PowerShell, working path F:/iProgramming/iProjects/temp/xingguo.
- No Flutter/Dart/adb/Android SDK or Visual Studio C++ toolchain in normal paths examined. No Android SDK environment variables. No matching Visual Studio installation from vswhere; build compiler/CMake/Ninja not on PATH.
- Python 3.10, Node 24.13, Java17/keytool, .NET8.0.423, Go, FFmpeg, Git and 7-Zip present. Trellis 0.6.17 initialized. No product repository or Flutter source is present.

## SHA-256 of sample binaries

| Sample | Bytes | SHA-256 |
|---|---:|---|
| 星果短剧-0.29.63.exe | 42694079 | 8c1ed8a0781bd17a7f7123eac4b4ad1f32e8367fb18308cc421420add37167e5 |
| 星果短剧-0.43.111-安卓7.0-arm64.apk | 44765710 | 8c2a9fcbe79f901665627543ab33e1839d351e4b4416b5442bd1dc49a57a504a |
| 星果短剧-0.43.111-arm32.apk | 26345927 | 9e0bc48612d9f28149d490c81941d95ba7184c6bf1d9ed8467678b56e51d5668 |

## Static technology evidence

Windows reports 0.29.63.2963. PE x64 wraps 26 contiguous XGTVPAK2 package entries including a Flutter runner, Flutter engine, x86_64 Dart AOT ELF app.so, and Windows video plugin. Flutter runner imports video_player_win_plugin.dll and flutter_windows.dll; plugin imports MFPlat.DLL and d3d11.dll.

Both Android manifests report com.starfruit.tv versionName 0.43.111, versionCode547, minimum API24, compile/target API36, Flutter embedding v2 and optional Leanback. Android DEX has native TV activities, Flutter video player and Media3/ExoPlayer classes. Both APK v2 signatures and content digests passed offline checks. Matching cert SHA-256 is dfbabf44e234941e349cf6a25d1fc593158e50ff08a7a78e22d38a30e8985a46. Publisher identity is not independently established.

Only Android ARM64 carries libduanju_core.so. Go 1.24.1 metadata reports duanjuapp/native/bridge, CGO_ENABLED=1, GOOS=android, GOARCH=arm64 and c-shared. Static exports DuanjuRequest and DuanjuFree do not establish actual business behavior or ARM32 fallback.

All sample engines identify Dart VM 3.14.0 stable with Nov 4, 2026 timestamp. Exact Flutter SDK revision is unknown. Android assets, DEX and manifest match across ABIs. Windows shares 18 same-path Flutter assets; 17 are identical to Android, including remote.html and ranking and pinyin data. File content does not prove actual runtime pairing or remote rules.

Actual build commands and test expectations are recorded in design.md. No third-party production host, paid media, backend auth or device-specific codec support has been established from this static evidence.
