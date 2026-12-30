# Visual golden checks

The required baseline matrix under `test/goldens/` contains 45 images at
1264×681, 1280×720 and 750×404. The base suite owns 21 images, following owns 15
and downloads owns 9. The suites use bundled fonts, deterministic catalog and
source responses, fixed following dates, a device pixel ratio of 1 and a text
scale of 1. The default Flutter golden comparator requires matching pixels.
The download captures focus Close and reject all network requests.

Generate and compare images on the existing Ubuntu 24.04 CI runner with Flutter
3.50.3 at revision `493b58a7f990b9f69491a0116208c713946ece77`. Local compatibility
checks can validate behavior. Pixel acceptance uses the pinned public runner.

## Generate a candidate

Run the workflow on the repository and reviewed feature branch after the
candidate changes and workflow dispatch have been authorized. Replace
`FEATURE_BRANCH` with that branch and record its exact commit.

```sh
gh workflow run build.yml --repo OWNER/REPOSITORY --ref FEATURE_BRANCH -f update_goldens=true -f release_signing=false
```

The generation step explicitly runs the base, following and download suites
before the complete offline suite. That suite compares the generated images,
and a separate run compares all three visual suites again. A missing suite or
matrix image fails. Existing Android, Windows, identity and optional live
checks retain their normal gates.

Download the `visual-baselines` artifact after the run. The archive includes
`test/goldens/` and `build/visual/metadata.json`. Review each image for the
intended screen, state, typography, posters, focus and clipping. Copy the
approved PNGs into the source `test/goldens/` directory, then commit them with
the visual change and its review reason. Preserve the original 36 PNGs and
their hashes until their changes have been checked. Review all 45 candidates,
including unchanged screens, and retain the candidate SHA, run and runAttempt.

A generation run compares against images produced during that run. Once
reviewed candidates are accepted, run a subsequent candidate with generation
disabled. The complete offline suite and the separate three-suite repeat must
both pass against those accepted files. For the final candidate, include the
approved live checks and keep the existing signing mode.

```sh
gh workflow run build.yml --repo OWNER/REPOSITORY --ref FEATURE_BRANCH -f update_goldens=false -f live=true -f release_signing=false
```

## Inspect a failed comparison

The `visual-evidence` artifact records the source commit and run, Flutter and
engine versions, runner image, font and lockfile hashes, viewport settings,
baseline hashes, the expected 45-image suite matrix and test outcomes. Failed
comparisons also upload Flutter's failure files with the expected image, actual
image and pixel differences.
Investigate the difference before generating new images.

The equivalent commands from the `app` directory are shown below.

```sh
flutter test --no-pub --update-goldens test/visual_golden_test.dart test/following_visual_golden_test.dart test/download_visual_golden_test.dart --reporter expanded
python3 tool/verify_visual_goldens.py
flutter test --no-pub --reporter expanded
flutter test --no-pub test/visual_golden_test.dart test/following_visual_golden_test.dart test/download_visual_golden_test.dart --reporter expanded
python3 tool/visual_metadata.py
```

The first command intentionally changes baselines and belongs only in a reviewed
update. Matrix verification checks required names and dimensions. The two test
commands that follow it compare without updating. Metadata records the actual
environment and outcomes. Preserve an initial failure and any later passing
run separately. Pixel baselines track regressions in this application. A
comparison against the original client also requires a valid reference
screenshot for that client.
