#!/usr/bin/env bash
set -euo pipefail
sdk="${ANDROID_HOME:?Set ANDROID_HOME}"
bt=$(find "$sdk/build-tools" -name apksigner -type f | sort -V | tail -1)
tools=$(dirname "$bt")
cd build/app/outputs/flutter-apk
exec > >(tee verification.txt) 2>&1
for abi in armeabi-v7a arm64-v8a; do
  apk="app-$abi-release.apk"
  info=$("$tools/aapt" dump badging "$apk")
  grep -E "^(package:|sdkVersion:|targetSdkVersion:|native-code:)" <<< "$info"
  grep -q "^package: name='studio.xingyu.xingyu' .*versionName='1.0.0'" <<< "$info"
  grep -q "^sdkVersion:'24'" <<< "$info"
  grep -q "^targetSdkVersion:'36'" <<< "$info"
  entries=$(unzip -Z1 "$apk")
  test "$(awk -F/ '$1=="lib" {print $2}' <<< "$entries" | sort -u)" = "$abi"
  for lib in libapp.so libflutter.so; do grep -Fxq "lib/$abi/$lib" <<< "$entries"; done
  for f in dawn dusk stars; do grep -Fxq "assets/flutter_assets/assets/media/$f.mp4" <<< "$entries"; done
  "$bt" verify --verbose --print-certs "$apk"
  sha256sum "$apk"
done
