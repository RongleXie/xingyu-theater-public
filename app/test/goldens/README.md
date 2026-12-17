# Visual golden baselines

`visual_golden_test.dart` is the single owner of the R3 baseline names. It
captures seven states at `1264×681`, `1280×720` and `750×404`, with the test
renderer's device pixel ratio and text scale fixed to `1`.

Normal CI runs compare against every checked in PNG and fail when a baseline is
missing. Generate candidates only in the pinned public CI environment with

```text
cd app
flutter test --no-pub --update-goldens test/visual_golden_test.dart
```

The test loads `MaterialIcons`, `NotoSansSC` and `MaShanZheng` from the app
bundle. Hongguo posters are served by a strict in-memory client backed by the
existing local JPEGs, so the suite never contacts an external host. It also
checks that decoded poster pixels contain nonblank imagery before a candidate
is accepted.

Baselines are intentionally generated in CI. A local run without Flutter or
the pinned Linux renderer cannot produce equivalent files. When a baseline is
updated, retain the actual, expected and diff images from the CI artifact and
record the reason with the commit.
