# Technical design

## Boundaries

This task prepares the repository for release review. It does not change application behavior, Flutter sources, CI logic, or public mirror content. The only destructive operation is removal of the explicitly identified local historical artifacts.

## Evidence flow

1. Capture the exact root APK/EXE paths and recursive file counts and byte totals for `dist` and `.toolchain`.
2. Run the existing public snapshot and delivery verifiers before deletion to establish the current baseline.
3. Delete only the four root release files and the two named directories.
4. Verify the targets are absent, the tracked source tree is unchanged, and the public snapshot boundary still passes.
5. Write a release-readiness report under the task directory with CI run IDs, source fingerprints, remaining manual acceptance items, and the deletion record.

## Compatibility and rollback

The deleted files are untracked historical materials without current release manifests. They are not inputs to the Flutter build or public mirror. Recovery requires restoring them from an external backup, so the report must state this limitation. If a pre-deletion verifier fails, stop before deletion and report the blocker.
