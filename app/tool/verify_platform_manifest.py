"""Validate the platform release manifest shape without requiring a toolchain."""

import json
import hashlib
import re
import sys
from pathlib import Path


def validate(path: Path) -> None:
    value = json.loads(path.read_text(encoding="utf-8"))
    if value.get("version") != 1:
        raise ValueError("unsupported manifest version")
    if value.get("platform") not in {"android", "windows", "ohos"}:
        raise ValueError("unsupported platform")
    if not isinstance(value.get("package"), str) or not value["package"]:
        raise ValueError("missing package")
    artifacts = value.get("artifacts")
    if not isinstance(artifacts, list) or any(
        not isinstance(item, dict)
        or not isinstance(item.get("path"), str)
        or not isinstance(item.get("sha256"), str)
        or not re.fullmatch(r"[a-fA-F0-9]{64}", item.get("sha256", ""))
        for item in artifacts
    ):
        raise ValueError("invalid artifacts")
    root = path.resolve().parent
    for item in artifacts:
        artifact = (root / item["path"]).resolve()
        if root not in artifact.parents:
            raise ValueError("artifact path escapes manifest directory")
        if not artifact.is_file():
            raise ValueError("artifact is missing")
        digest = hashlib.sha256(artifact.read_bytes()).hexdigest()
        if digest.lower() != item["sha256"].lower():
            raise ValueError("artifact SHA-256 mismatch")


if __name__ == "__main__":
    validate(Path(sys.argv[1]))
