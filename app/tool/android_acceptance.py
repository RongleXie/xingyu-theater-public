"""Check the Android acceptance contract without requiring an Android device."""

import argparse
import json
import re
from pathlib import Path


ROOT = Path(__file__).parents[1]
MANIFEST = ROOT / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
GRADLE = ROOT / "android" / "app" / "build.gradle.kts"
PUBSPEC = ROOT / "pubspec.yaml"
NETWORK_SECURITY = ROOT / "android" / "app" / "src" / "main" / "res" / "xml" / "network_security_config.xml"


def require(text: str, pattern: str, name: str, checks: list[dict]) -> None:
    checks.append({"name": name, "passed": re.search(pattern, text, re.MULTILINE) is not None})


def inspect() -> dict:
    manifest = MANIFEST.read_text(encoding="utf-8")
    gradle = GRADLE.read_text(encoding="utf-8")
    pubspec = PUBSPEC.read_text(encoding="utf-8")
    network_security = NETWORK_SECURITY.read_text(encoding="utf-8")
    checks: list[dict] = []
    require(manifest, r"android.permission.INTERNET", "internet permission", checks)
    require(manifest, r"FOREGROUND_SERVICE_MEDIA_PLAYBACK", "media playback permission", checks)
    require(manifest, r"foregroundServiceType=\"mediaPlayback\"", "media playback service type", checks)
    require(manifest, r"android:screenOrientation=\"sensorLandscape\"", "landscape activity", checks)
    require(manifest, r"android:name=\"android\.permission\.FOREGROUND_SERVICE_CONNECTED_DEVICE\"[\s\S]*?tools:node=\"remove\"", "connected device permission removed", checks)
    require(manifest, r"android:name=\"android\.permission\.ACCESS_WIFI_STATE\"[\s\S]*?tools:node=\"remove\"", "wifi permission removed", checks)
    require(gradle, r"applicationId = \"studio\.xingyu\.xingyu\"", "application id", checks)
    require(gradle, r"namespace = \"studio\.xingyu\.xingyu\"", "package namespace", checks)
    require(gradle, r"minSdk = 24", "minimum sdk", checks)
    require(gradle, r"XINGYU_RELEASE_SIGNING_REQUIRED", "release signing gate", checks)
    require(pubspec, r"remote_web/index\.html", "remote web asset", checks)
    require(pubspec, r"assets/catalog\.json", "catalog asset", checks)
    require(network_security, r"<base-config cleartextTrafficPermitted=\"false\"", "cleartext denied by default", checks)
    require(network_security, r"<domain includeSubdomains=\"false\">127\.0\.0\.1</domain>", "IPv4 loopback media relay allowed", checks)
    checks.append({
        "name": "numeric loopback is not the Android relay allowlist",
        "passed": "<domain includeSubdomains=\"false\">localhost</domain>" not in network_security,
    })
    failures = [item["name"] for item in checks if not item["passed"]]
    return {
        "version": 1,
        "platform": "android",
        "checks": checks,
        "ci_proven": [item["name"] for item in checks if item["passed"]],
        "device_required": [
            "安装并启动 Android APK",
            "验证横屏焦点、系统媒体控制和后台播放",
            "验证真实红果网络、超时和恢复",
        ],
        "passed": not failures,
        "failures": failures,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    report = inspect()
    encoded = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(encoded, encoding="utf-8")
    print(encoded, end="")
    if not report["passed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
