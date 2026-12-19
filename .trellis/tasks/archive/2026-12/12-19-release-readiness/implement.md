# Implementation plan

1. Re-read the PRD and full audit report. Record the exact deletion targets, counts, sizes, and current Git status.
2. Run `python app/tool/check_public_snapshot.py --public-root <verified-public-stage>` when the existing public staging directory is available, plus `python -m compileall -q app/tool` and `git diff --check`.
3. Delete the two root APK files, two root EXE files, `dist`, and `.toolchain` only. Do not remove `.trellis`, `.agents`, `.codex`, `app`, `.github`, or reports.
4. Verify all six targets are absent, no tracked application file changed, and no new private material entered the public snapshot.
5. Create `release-readiness-report.md` in the task directory with baseline evidence, deletion record, remaining acceptance items, and exact validation results.
6. Run a final full-scope check covering Git status, public snapshot boundaries, delivery mirror comparison if its staging checkout is available, and static tool checks.

## Review gates

- Stop before deletion if any target resolves outside the repository root.
- Stop before deletion if the baseline public boundary or static checks fail for an unrelated reason.
- After deletion, verify the release artifacts are absent and explicitly state that Android, HarmonyOS, Windows manual, live Hongguo, and private-CI billing checks remain pending.
