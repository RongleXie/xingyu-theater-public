# Implementation and verification

1. After explicit plan approval validate context, start the task and review the existing storage, playback, widget and Windows release tests.
2. Add regressions in app/test/catalog_test.dart and bootstrap_test.dart for lock contention, error stages, privacy, unchanged originals and schema protection. Implement R2 in catalog and bootstrap.
3. Cover R1 and R3 in app/test/playback_test.dart and widget_test.dart with temporary playback, stale owners, failed saves, close before the next checkpoint and bounded shutdown. Implement playback and UI changes. Check disposal and retries across episodes.
4. Extend the existing Windows release probe for R4. Preserve two increasing checkpoints and migration checks. Reuse each test directory for relaunch and clean up both processes. Update README.md for changed persistence and verification behavior.
5. From app run flutter pub get --offline --enforce-lockfile, dart format --output=none --set-exit-if-changed lib test integration_test, flutter analyze --no-pub and flutter test --no-pub sequentially. Check Python syntax and git diff --check. Use isolated Windows tests with existing tools. Avoid running two Flutter commands against the same build tree.
6. Review all changes, owner sequencing and rollback boundaries. Stage only intended app files and README. Use the authorized private CI for Windows release checks and Android build. Inspect logs and matching artifact metadata. Report evidence separately for local and CI, and document limitations. Do not ship diagnostics or test data.
