import json
import hashlib
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).parents[1]
SCRIPT = ROOT / "tool" / "verify_platform_manifest.py"


def test_platform_manifest(tmp_path):
    manifest = tmp_path / "manifest.json"
    artifact = tmp_path / "app.hap"
    artifact.write_bytes(b"harmon y artifact")
    digest = hashlib.sha256(artifact.read_bytes()).hexdigest()
    manifest.write_text(
        json.dumps(
            {
                "version": 1,
                "platform": "ohos",
                "package": "studio.xingyu.xingyu",
                "artifacts": [{"path": "app.hap", "sha256": digest}],
            }
        ),
        encoding="utf-8",
    )
    subprocess.run([sys.executable, str(SCRIPT), str(manifest)], check=True)

    value = json.loads(manifest.read_text(encoding="utf-8"))
    value["artifacts"][0]["sha256"] = "0" * 64
    manifest.write_text(json.dumps(value), encoding="utf-8")
    result = subprocess.run(
        [sys.executable, str(SCRIPT), str(manifest)],
        check=False,
        capture_output=True,
        text=True,
    )
    assert result.returncode != 0
