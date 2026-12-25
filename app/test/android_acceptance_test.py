import json
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).parents[1]
SCRIPT = ROOT / "tool" / "android_acceptance.py"


def test_android_acceptance_report() -> None:
    result = subprocess.run(
        [sys.executable, str(SCRIPT)],
        check=True,
        capture_output=True,
        text=True,
    )
    report = json.loads(result.stdout)
    assert report["platform"] == "android"
    assert report["passed"] is True
    assert "安装并启动 Android APK" in report["device_required"]
    assert "media playback service type" in report["ci_proven"]
    assert "IPv4 loopback media relay allowed" in report["ci_proven"]
    assert "localhost excluded from IPv4 relay allowlist" in report["ci_proven"]
