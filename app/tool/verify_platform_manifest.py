"""Validate the platform release manifest shape without requiring a toolchain."""

import json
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
        for item in artifacts
    ):
        raise ValueError("invalid artifacts")


if __name__ == "__main__":
    validate(Path(sys.argv[1]))
