"""Verify the committed visual golden matrix and PNG dimensions."""

from pathlib import Path
import struct


ROOT = Path(__file__).resolve().parents[1]
GOLDENS = ROOT / "test" / "goldens"
SIZES = ((1264, 681), (1280, 720), (750, 404))
SUITES = {
    "test/visual_golden_test.dart": (
        "localHome",
        "hongguoHome",
        "hongguoLoading",
        "hongguoFailure",
        "localDetails",
        "hongguoDetails",
        "hongguoNoPreview",
    ),
    "test/following_visual_golden_test.dart": (
        "followingempty",
        "followingloading",
        "followingcachedFailure",
        "followingcoldFailure",
        "followingbadge",
    ),
    "test/download_visual_golden_test.dart": (
        "downloadManagement",
        "downloadCompletedSearch",
        "downloadCompletedNoMatch",
    ),
}
STATES = tuple(state for states in SUITES.values() for state in states)


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()
    if (len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n"
            or data[12:16] != b"IHDR"):
        raise ValueError(f"not a PNG with IHDR: {path.name}")
    width, height = struct.unpack(">II", data[16:24])
    return width, height


def main() -> None:
    expected = {
        f"{state}_{width}x{height}.png"
        for state in STATES
        for width, height in SIZES
    }
    actual = {path.name for path in GOLDENS.glob("*.png")}
    missing = sorted(expected - actual)
    unexpected = sorted(actual - expected)
    errors = []
    if missing:
        errors.append("missing: " + ", ".join(missing))
    if unexpected:
        errors.append("unexpected: " + ", ".join(unexpected))
    for name in sorted(expected & actual):
        path = GOLDENS / name
        suffix = name[:-4].rsplit("_", 1)[-1]
        width, height = (int(value) for value in suffix.split("x"))
        try:
            actual_size = png_size(path)
        except (OSError, ValueError) as error:
            errors.append(str(error))
            continue
        if actual_size != (width, height):
            errors.append(
                f"{name}: expected {width}x{height}, got {actual_size[0]}x{actual_size[1]}"
            )
    if errors:
        raise SystemExit("Visual golden verification failed\n" + "\n".join(errors))
    print(f"Visual golden matrix verified: {len(expected)} PNGs, {len(SIZES)} viewports")


if __name__ == "__main__":
    main()
