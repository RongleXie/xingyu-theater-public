# 执行计划

## Phase 1. Visual fixture design

1. Read the current visual golden harness and follow update widget tests.
2. Add deterministic Hongguo follow-update fixture states without live HTTP or native decoder creation.
3. Keep the fixture profile-scoped and use the existing HongguoFeed API rather than a second production state model.

## Phase 2. Golden generation and review

1. Trigger public Build theater with update_goldens=true on the candidate application commit.
2. Download visual-baselines and inspect every new PNG at all three sizes. Check badge placement, status text, focus ring, clipping and fallback states.
3. If approved, copy only the reviewed PNGs into app/test/goldens/ and run the visual suite again without update mode.

## Phase 3. Full validation

1. Run Dart formatting with the CI-pinned formatter through public CI.
2. Run Flutter analyze, offline tests and visual comparison.
3. Run Windows release/playback and Android release build.
4. Run verify-release-pair and locally recheck all manifest hashes.
5. Preserve run ID, head SHA, manifest values and artifact location in the review report.

## Phase 4. Delivery boundary review

1. Confirm public snapshot allowlist passes.
2. Confirm no private Trellis metadata, credentials or .artifacts/ is in the public commit.
3. Record private Actions quota blocking and the exact recovery date if available.
4. Keep OHOS, update installation, danmaku, notifications and remote switch as deferred items.

## Risk files

- app/test/visual_golden_test.dart
- app/test/support/visual_test_support.dart
- app/test/goldens/
- app/test/hongguo_feed_test.dart
- app/test/hongguo_home_test.dart
- app/tool/visual_metadata.py
- .github/workflows/build.yml

## Validation commands

- dart format --output=none --set-exit-if-changed lib test integration_test
- flutter analyze --no-pub
- flutter test --no-pub --reporter expanded
- flutter test --no-pub test/visual_golden_test.dart --reporter expanded
- python tool/check_public_snapshot.py --public-root ..
- python tool/verify_release_pair.py ...

## Rollback

If a candidate golden is visually wrong or flaky, revert only the candidate image and fixture changes. Do not change production follow-update persistence to make a golden pass.
