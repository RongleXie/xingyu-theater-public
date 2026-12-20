# P0 technical design

## Media boundary

Introduce a `MediaPlan` value object and a `MediaResolver` interface between `Episode` and `Playback`. A plan contains stable episode identity, URL, headers, quality, line ID, subtitle descriptors, and whether the media is local. `Playback` keeps the existing `PlaybackBackend` injection point and consumes a plan so local assets and online HTTP media share one lifecycle.

## Content model

Extend the catalog model with optional source, season, media candidates, and remote metadata while keeping existing JSON fields valid. Existing local catalog entries continue to use asset paths. Hongguo entries map to source `hongguo`, season `1`, and a media candidate only after the public preview has been verified.

## Downloads

Add a file-backed `DownloadStore` next to `library.json`. Jobs use stable IDs and explicit states `queued`, `downloading`, `paused`, `failed`, and `completed`. Network transfer writes a temporary file, flushes it, then atomically renames it. Store mutations are serialized through the same file queue and lock pattern already used by `Library`.

## Export and import

Export a versioned JSON envelope containing preferences, history, following, favorites, reservations, progress, and cached Hongguo metadata. Import validates the envelope fully before replacing the current snapshot through the existing atomic writer. A failed import leaves the current library untouched. Download files are excluded from the JSON export.

## Compatibility

Existing `library.json` versions, local catalog JSON, remote control payloads, and Hongguo fixture behavior remain valid. New fields are optional and unknown fields are ignored.
