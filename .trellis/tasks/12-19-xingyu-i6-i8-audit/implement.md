# I6-I8 复审执行计划

1. Read current task history, latest commits and repository state.
2. Map I6, I7 and I8 implementation files to their regression tests.
3. Verify private/public remotes, HEADs, allowlist and source fingerprints.
4. Inspect the latest public CI run and private CI outcome.
5. Run read-only local verification commands that do not require system components.
6. Produce a final evidence table with confirmed items, gaps, external blockers and risks.

Validation commands

- `git status --short` and `git log --oneline`
- `python app/tool/check_public_snapshot.py --public-root <public-stage>`
- `python app/tool/verify_delivery.py --private-root . --public-root <public-stage>`
- `node app/tool/check_remote_search.mjs`
- `python -m compileall -q app/tool`
- `gh run view <run> --json status,conclusion,jobs`
