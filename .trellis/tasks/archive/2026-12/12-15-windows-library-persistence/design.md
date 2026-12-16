# Design

## Storage and playback
Keep Library as the sole writer. In app/lib/catalog.dart retain per-path ordering, the separate lock, latest-snapshot read, version guards, owner checks and flushed atomic replacement. Share the startup nonblocking acquisition policy with running operations. Retry known transient sharing or contention failures for approximately two seconds, releasing handles on every exit. Avoid abandoning pending blocking operations. Preserve file exception compatibility and carry the failing stage through directory creation, lock open, lock acquisition, read, temporary write and rename. Surface only safe stage labels and system codes in app/lib/bootstrap.dart and playback feedback.

In app/lib/playback.dart use the existing detached temporary Library pattern when storage prevents a new progress session. Keep disk and memory ownership separate, route writes back to their originating instance, retain the latest known position, and never merge temporary progress into disk. Preserve generation guards, retries for already-owned unsaved disk progress, and existing decoder and network error handling. In app/lib/main.dart display the affected scope of temporary progress. Keep unrelated writable library features working. No fallback path for mismatched schema as a writable file.

## Exit and verification
Use the Flutter exit request observer for normal Windows closes. Capture the position before teardown, await outstanding writes and bound total exit delay. Share the exit future for repeated close requests. Preserve background pause and the synchronous dispose fallback. Verify callback delivery with packaged CI. Use an isolated launch pair per test in app/tool/check_release.py. Check final on-disk position before relaunch and distinguish resume from reading an old JSON value by requiring new ownership and advancement beyond that position. Preserve the original migration checks. Use deterministic mock timing for the gap between checkpoints.

## Compatibility and rollback
Keep the existing v1 read and v2 write protocol. A later process may retry disk access. Temporary changes disappear on exit. No destructive repairs, new permissions or secondary files for persistence. Roll back the focused change together with its tests if release checks fail. Historical OS error 5 requires independent reproduction before claiming a cause.
