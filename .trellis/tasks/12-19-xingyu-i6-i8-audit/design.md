# I6-I8 只读复审设计

## Evidence boundaries

- Private source of truth: current checkout and `origin/main`.
- Public delivery evidence: `xingyu-theater-public` main and its latest completed workflow.
- Application claims require source and test references. CI claims require a run ID and job result.
- Mirror claims require `check_public_snapshot.py`, `verify_delivery.py`, and source fingerprint output.

## Review flow

1. Inspect task history, commit graph, dirty paths and active remotes.
2. Inspect I6-I8 implementation and tests with `rg` and focused file reads.
3. Query private and public GitHub run metadata and logs.
4. Run read-only mirror, fingerprint, Python and remote-search checks available locally.
5. Classify every acceptance criterion as confirmed, partially confirmed, unconfirmed or externally blocked.
6. Record temporary files and follow-up risks without modifying them.

## Safety and rollback

This task has no product mutation. Any generated command output stays outside tracked application files.
