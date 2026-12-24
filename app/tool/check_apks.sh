#!/usr/bin/env bash
set -euo pipefail
sdk="${ANDROID_HOME:?Set ANDROID_HOME}"
bt=$(find "$sdk/build-tools" -name apksigner -type f | sort -V | tail -1)
tools=$(dirname "$bt")
cd build/app/outputs/flutter-apk
exec > >(tee verification.txt) 2>&1
signer=''
expected_signer="${XINGYU_EXPECTED_CERT_SHA256:-}"
expected_signer="${expected_signer,,}"
if [[ "${XINGYU_RELEASE_SIGNING_REQUIRED:-false}" == 'true' && -z "$expected_signer" ]]; then
  echo 'XINGYU_EXPECTED_CERT_SHA256 is required for a release-signed build' >&2
  exit 1
fi
if [[ -n "$expected_signer" && ! "$expected_signer" =~ ^[a-fA-F0-9]{64}$ ]]; then
  echo 'XINGYU_EXPECTED_CERT_SHA256 must be a SHA-256 digest' >&2
  exit 1
fi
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
  code=1001
  if [[ "$abi" == arm64-v8a ]]; then code=2001; fi
  grep -q "^package: .*versionCode='$code'" <<< "$info"
  verified=$("$bt" verify --verbose --print-certs "$apk")
  printf '%s\n' "$verified"
  grep -q '^Number of signers: 1$' <<< "$verified"
  current=$(awk '/certificate SHA-256 digest:/ {print $NF}' <<< "$verified" | sort -u)
  [[ "$current" =~ ^[a-fA-F0-9]{64}$ ]]
  if [[ -n "$expected_signer" && "$current" != "$expected_signer" ]]; then
    echo "APK signer does not match XINGYU_EXPECTED_CERT_SHA256 for $abi" >&2
    exit 1
  fi
  if [[ -n "$signer" && "$signer" != "$current" ]]; then
    echo 'Split APK signing certificates differ' >&2
    exit 1
  fi
  signer=$current
  sha256sum "$apk"
done
