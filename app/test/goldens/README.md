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
