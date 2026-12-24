# OHOS readiness boundary

The repository now contains an OHOS Flutter project skeleton under app/ohos.
It is not a release until a real HAP is produced, installed, and exercised on a
device. A connected HarmonyOS device alone does not prove that the Flutter
application builds, installs, or plays media on the device.

Run the probe from the repository root:

    python app/tool/ohos_readiness.py --json

The probe reports verified only when all three pieces of evidence exist in the
checkout:

1. A complete OHOS project with build-profile.json5, oh-package.json5 and the
   entry module manifest.
2. A real .hap artifact under the project root.
3. At least one target reported by hdc list targets.

When any piece is missing it reports blocked, lists the missing evidence and
keeps native OHOS delivery disabled. The current local blocker is the missing
real HAP. The project maintainer must complete the Hvigor/signing chain, build
and install the HAP, then record playback, pause, resume and profile storage
evidence.
