# Visual golden checks

The baseline images under `test/goldens/` cover the current application UI at
1264×681, 1280×720 and 750×404. They use the bundled fonts, deterministic catalog
and source responses, a device pixel ratio of 1 and a text scale of 1. The
default Flutter golden comparator requires matching pixels.

Generate and compare images on the existing Ubuntu 24.04 CI runner with Flutter
3.50.3 at revision `493b58a7f990b9f69491a0116208c713946ece77`. A local SDK is optional.

## Generate a candidate

Run the workflow on the repository and commit being reviewed.

```sh
gh workflow run build.yml --repo OWNER/REPOSITORY --ref main -f update_goldens=true
```

The generation step runs before the complete offline suite. That suite compares
the generated images, and a separate golden test run compares them again. All
existing Android, Windows and optional live checks retain their normal gates.
Use `-f live=true` as an additional input when the same candidate needs live
source and native HTTPS verification.

Download the `visual-baselines` artifact after the run. The archive includes
`test/goldens/` and `build/visual/metadata.json`. Review each image for the
intended screen, state, typography, posters, focus and clipping. Copy the
approved PNGs into the source `test/goldens/` directory, then commit them with
the visual change and its review reason. Ordinary pushes only compare the
committed images.

## Inspect a failed comparison

The `visual-evidence` artifact records the source commit and run, Flutter and
engine versions, runner image, font and lockfile hashes, viewport settings,
baseline hashes and test outcomes. Failed comparisons also upload Flutter's
failure files with the expected image, actual image and pixel differences.
Investigate the difference before generating new images.

The equivalent commands from the `app` directory are shown below.

```sh
flutter test --no-pub --update-goldens test/visual_golden_test.dart --reporter expanded
flutter test --no-pub --reporter expanded
flutter test --no-pub test/visual_golden_test.dart --reporter expanded
python3 tool/visual_metadata.py
```

The first command intentionally changes baselines and belongs only in a reviewed
update. The following two commands compare without updating. Pixel baselines
track regressions in this application. A comparison against the original
client also requires a valid reference screenshot for that client.
