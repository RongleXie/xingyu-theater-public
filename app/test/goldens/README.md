# Visual golden baselines

The required matrix contains 45 PNGs at `1264×681`, `1280×720` and `750×404`,
with device pixel ratio and text scale fixed to `1`.

| Suite | States | PNGs |
| --- | --- | --- |
| `visual_golden_test.dart` | Seven local and Hongguo home/detail states | 21 |
| `following_visual_golden_test.dart` | Empty, loading, cached failure, cold failure and update badge | 15 |
| `download_visual_golden_test.dart` | Management, completed English search and completed no match | 9 |

Download prefixes are `downloadManagement`, `downloadCompletedSearch` and
`downloadCompletedNoMatch`. Every filename ends in `_<width>x<height>.png`.
`tool/verify_visual_goldens.py` owns the complete required name/size matrix,
which also supplies the expected matrix recorded in visual metadata.

Normal CI runs compare against every checked in PNG and fail when a baseline is
missing. Generate candidates only in the pinned public CI environment with

```text
cd app
flutter test --no-pub --update-goldens test/visual_golden_test.dart test/following_visual_golden_test.dart test/download_visual_golden_test.dart --reporter expanded
```

The suites load `MaterialIcons`, `NotoSansSC` and `MaShanZheng` from the app
bundle. Hongguo posters use a strict in-memory client backed by local JPEGs.
Following dates use a fixed local clock. Download views reuse twelve
authorized and two restricted local jobs, reject all network requests and
focus Close before capture to avoid a blinking caret. The tests check decoded
poster pixels whenever a screen contains images.

Generate candidates on the pinned public Ubuntu runner described in
`tool/VISUAL_TESTING.md`, using a reviewed feature branch. Preserve the
previous 36 images until their differences have been reviewed. Inspect all
45 candidates and record the reason for each accepted change.

Comparisons in a generation run use the newly generated files. After image
review and acceptance, a subsequent candidate must pass the complete offline
suite and all three visual suites with `update_goldens=false`. Retain the
candidate SHA, run, runAttempt, metadata and any expected/actual/diff evidence.
Local compatibility previews do not establish pinned-renderer acceptance.

## Reviewed V6 generation

The accepted V6 images were generated from public commit
`589ea662ab5919c38a40cf405d48e5466f103da3` in
`RongleXie/xingyu-theater-public`, run `52723846299`, attempt `1`.
The source artifact is `visual-baselines`, ID `18228594447`, with archive
SHA-256 `1d49f614c52029a5ac166ca50f83810601c5b2692787bf1b1f3b35bc4827f6cd`.
Its visual metadata SHA-256 is
`815652d047494cdc52f33b47e1b909ae091d9f2b088081d732a7f180fe653c8e`.
The renderer used Flutter `3.50.3`, framework revision
`493b58a7f990b9f69491a0116208c713946ece77`, and the bundled fonts.

All 45 original images were reviewed at the three required sizes. The 21
base images and three following-empty images retain their previous bytes.
Twelve following images update the loading, cached-failure, cold-failure and
badge status text. Nine new images cover download management, completed
English search and completed no-match. Long titles remain ellipsized, lists
remain scrollable and the Close action retains visible keyboard focus.

That generation run failed its separate Windows native-evidence extraction.
Image acceptance preserves that failed run result. A later candidate with
`update_goldens=false` must establish ordinary full-suite and repeated
three-suite comparison against these reviewed files.
