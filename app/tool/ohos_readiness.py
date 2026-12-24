"""Probe whether this checkout has enough evidence for an OHOS release.

The probe deliberately reports blocked when the checkout has only the release
boundary files or a sample manifest. A connected device alone is not evidence
that this application builds or runs on OHOS.
"""

from __future__ import annotations

import argparse
import json
import os
from datetime import datetime, timezone
from pathlib import Path
import shutil
import subprocess
from typing import Any


PROJECT_MARKERS = (
    Path("build-profile.json5"),
    Path("oh-package.json5"),
    Path("entry") / "src" / "main" / "module.json5",
)


def _run(command: list[str], timeout: float = 10) -> tuple[int, str, str]:
    try:
        result = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return 127, "", str(error)
    return result.returncode, result.stdout.strip(), result.stderr.strip()


def _find_hdc(explicit: str | None) -> str | None:
    if explicit:
        return explicit if Path(explicit).is_file() else None
    from_path = shutil.which("hdc")
    if from_path:
        return from_path
    sdk_root = os.environ.get("OHOS_SDK_ROOT")
    if sdk_root:
        candidate = Path(sdk_root) / "default" / "openharmony" / "toolchains" / "hdc.exe"
        if candidate.is_file():
            return str(candidate)
    return None


def _targets(hdc: str | None) -> tuple[list[str], str | None]:
    if not hdc:
        return [], "hdc was not found"
    code, stdout, stderr = _run([hdc, "list", "targets"])
    if code != 0:
        return [], stderr or stdout or f"hdc exited with {code}"
    targets = [line.strip() for line in stdout.splitlines() if line.strip()]
    return targets, None


def probe(project_root: Path, hdc_path: str | None = None) -> dict[str, Any]:
    project_root = project_root.resolve()
    markers = [str(path) for path in PROJECT_MARKERS if (project_root / path).exists()]
    project_present = len(markers) == len(PROJECT_MARKERS)
    hap_candidates = sorted(
        str(path.relative_to(project_root))
        for path in project_root.rglob("*.hap")
        if path.is_file()
    )
    hdc = _find_hdc(hdc_path)
    targets, hdc_error = _targets(hdc)
    blockers: list[str] = []
    if not project_present:
        blockers.append(
            "the checkout has no complete OHOS project markers, only the release boundary"
        )
    if not hap_candidates:
        blockers.append("no real HAP artifact exists under the checkout")
    if not targets:
        blockers.append("no connected OHOS device was reported by hdc")
    result = {
        "schemaVersion": 1,
        "observedAtUtc": datetime.now(timezone.utc).isoformat(),
        "status": "verified" if not blockers else "blocked",
        "projectRoot": str(project_root),
        "projectMarkers": markers,
        "projectComplete": project_present,
        "hapCandidates": hap_candidates,
        "hdcPath": hdc,
        "connectedTargets": targets,
        "hdcError": hdc_error,
        "blockers": blockers,
        "owner": "project-maintainer",
        "nextAction": (
            "Build and install the real application HAP, then record playback evidence."
            if not blockers
            else (
                "Build the OHOS project into a real HAP, then install it and record playback evidence."
                if project_present
                else "Create the real OHOS project and HAP before claiming native OHOS delivery."
            )
        ),
    }
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--project-root",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "ohos",
    )
    parser.add_argument("--hdc", help="path to hdc.exe")
    parser.add_argument("--json", action="store_true", help="print JSON instead of a summary")
    args = parser.parse_args()
    result = probe(args.project_root, args.hdc)
    if args.json:
        print(json.dumps(result, indent=2, ensure_ascii=False))
    else:
        print(f"OHOS readiness: {result['status']}")
        for blocker in result["blockers"]:
            print(f"- {blocker}")
    raise SystemExit(0 if result["status"] == "verified" else 2)


if __name__ == "__main__":
    main()
