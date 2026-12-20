import json
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).parents[1]
SCRIPT = ROOT / "tool" / "verify_platform_manifest.py"


def test_platform_manifest(tmp_path):
    manifest = tmp_path / "manifest.json"
    manifest.write_text(
        json.dumps(
            {
                "version": 1,
                "platform": "ohos",
                "package": "studio.xingyu.xingyu",
                "artifacts": [{"path": "app.hap", "sha256": "abc"}],
            }
        ),
        encoding="utf-8",
    )
    subprocess.run([sys.executable, str(SCRIPT), str(manifest)], check=True)
