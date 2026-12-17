# Technical Design

## Existing state and code boundary

Workspace currently contains three offline analyzed binary samples and a client analysis report. There is no Git product source, Flutter/Dart/Android SDK or Windows C++ build toolchain. Create an original Flutter project in a new tracked source root. Preserve sample binaries and exclude them from source and releases. Never copy AOT snapshots, the ARM64 private Go library, original website, interface URLs/credentials, commercial video, trademark or signing key.

Product source consists of shared Flutter/Dart domain, state and screens, a native Android/Media3 adapter, a standard CMake Windows/Media Foundation runner, original standalone remote_web UI, authored offline fixtures, automated tests, pinned dependencies and a CI/build manual. Trellis tasks/specs track actual evidence.

## Interfaces and data flow

CatalogRepository owns title, episode, board and search behavior. A bundled FixtureCatalogRepository is the executable default. Stable and validated series/episode IDs, ranking data and Chinese search fixtures power offline navigation. A future owner-authorized service can implement the repository contract independently. LocalLibraryStore persists favorites, reservations and each episode's PlaybackProgress in app-owned device storage.

PlaybackBackend exposes load, ready/error/completed, play, pause, seek, position/duration, lifecycle and dispose. A single PlaybackController owns current episode and monotonically increasing PlaybackGeneration. TV controls and phone commands use the same controller. Stale player callbacks and stale episode commands are dropped. Persist progress on pause, stop, episode switch and app lifecycle detach.

Android uses a maintained and actually API 24 compatible Media3 integration. Windows uses a supported Media Foundation plugin in the standard Flutter CMake runner. Test each Android ABI and Windows target directly. Do not infer codec support from file names or import the sample cgo bridge.

TV screen interaction uses visible focus, initial selection, D-pad, arrow/enter/back, scroll reveal and return-focus state. Test a true Android TV or D-pad environment and Windows keyboard input.

## Phone pairing boundary

Author an original responsive mobile page. Build an opt-in LAN service with a versioned JSON schema. Start disabled, bind to a user-selected local interface, issue a short lived one use pairing token, limit clients/body size/rates, validate source/origin, command schema, episode ID and generation, revoke on shutdown/network change, and sync current playback state before enabling post-refresh commands. Never relay media.

Protocol events cover pairing, catalog search, playback commands/state, expiry/revocation, ping and errors. Tests reject wrong/replayed/expired token, malicious origin, malformed/stale command, payload overflow, rate abuse, stale playback, shutdown and reconnect edge cases.

## Source and build chain

After plan approval, acquire verified official SDK releases and record the exact Flutter/Dart revision, Java/JDK, Android platform/build-tools, Gradle wrapper, CMake/Ninja, Windows SDK/MSVC and plugin versions. Check in Dart and Gradle lock files. Use a new independent app ID and owner-controlled release key. Never commit a secret or machine SDK path.

~~~powershell
flutter doctor -v
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter test integration_test
flutter build apk --release --split-per-abi
flutter build windows --release
apkanalyzer manifest print <apk>
apksigner verify --verbose --print-certs <apk>
adb install <apk>
~~~

Parse real APK ABI/manifest/signature/hash and real Windows DLL dependencies. Build separately on Android-capable and Windows-capable CI workers. Validate API24 ARM32, ARM64 TV, Windows x64 clean system and phone browser over the same local network. Missing device means unverified.

## Risks

- Missing SDK: use approved official setup, continue authorized independent code work, keep inaccessible builds incomplete.
- Codec availability varies. Display recoverable errors and record exact successful device/media pairs.
- LAN protocol increases exposure. Keep listener off until pairing/authorization/limits/lifecycle tests pass.
- Unknown sample Go native behavior stays out of scope. Add new first party native logic only for a tested requirement.
- Platform adapters can roll back independently behind shared controller; never conceal a failed required target.
