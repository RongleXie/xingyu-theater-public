# Research: I2 visual baseline

- Query: Establish measurable evidence for homepage and detail-page visual restoration before I2 implementation.
- Scope: internal
- Date: 2026-12-16

## Findings

### Reference asset

- `C:/Users/Rong/AppData/Local/Temp/pebrel-paste-b2l9Az.png` exists and is a 1264x681 PNG (1,074,996 bytes, last modified 2026-12-13). It is the supplied homepage reference image. The file is local and must not be copied into the public mirror or source tree.
- The current widget geometry treats 1264x681 as the canonical TV viewport and scales from `box.maxWidth / 1264`. Existing tests also cover 1280x720 and 1920x1080 in `app/test/home_layout_test.dart`.

### Existing measurable layout contract

- `app/lib/discover.dart:695-735` computes the home scale from the 1264px reference width and positions the content at approximately `left=60.5`, `top=121`. The spotlight card is `1143x246` at the reference viewport.
- `app/lib/discover.dart:721-734` uses 60.5px horizontal inset for the main content.
- `app/lib/discover.dart:923` renders more cards in batches of 24. `app/lib/hongguo_home.dart:5` defines the batch size.
- `app/test/widget_test.dart:217-257` checks hero bounds, six-column card positions, focus traversal, and keyboard carousel behavior at widths 1264, 750, 640, and 375.
- `app/test/home_layout_test.dart:14-90` checks 1264x681, 1280x720, and 1920x1080. It verifies the hero rectangle, last card bottom boundary, source button alignment, and focus return after opening local and Hongguo source panels.
- `app/test/hongguo_home_test.dart:381-404` checks the six-column home layout at 1264, 750, and 375 widths, but only asserts tile positions and hero height. It does not assert typography, colors, image crop, or loading/error visual states.

### Current detail-page implementation

- `app/lib/screens.dart:79-251` renders details with the same width-based scale. The poster uses 19% of the available width and a 0.253 height ratio, with a 14px scaled radius. Summary text, source attribution, action buttons, and episode grid share one scrollable view.
- `app/lib/screens.dart:242-255` displays progress labels as `续播 m:ss` and uses `ValueKey(e.id)` for episode buttons. The key and focus contract must remain stable during visual changes.
- `app/lib/episode_grid.dart` owns long episode-grid focus and scrolling. The frontend spec requires testing 3, 79, and 1000 episodes at 1264x681, with Home/End and directional navigation.

### State and focus constraints

- `.trellis/spec/frontend/quality-guidelines.md` requires separate FocusScopes for detail, player, and pairing pages, hidden layers excluded from focus, and restoration of the prior focus node on close.
- The same spec requires no overflow at small horizontal sizes and at 1280x720. It forbids changing `ValueKey` episode identity during UI changes.
- `.trellis/spec/frontend/quality-guidelines.md` also requires production startup to remain Hongguo discovery, local mode to remain explicit, and source failures to preserve cached content with retry.

### Gaps that I2 tests should add

1. Golden or pixel-tolerance checks for the supplied 1264x681 reference, covering hero crop, background/overlay colors, title baseline, top navigation, six-column card gaps, and source-button placement. Existing geometry checks cannot detect these differences.
2. Explicit loading, cached-refresh, cold network failure, and local-fallback screenshots or widget assertions for the Hongguo home.
3. Detail-page bounds at 1264x681 and 1280x720, including poster, title/summary baseline, action-row wrapping, attribution, and the first episode row.
4. Focus restoration checks after opening and closing detail, Hongguo source, online source, and search from both TV and narrow landscape widths.
5. Overflow assertions using `debugPrint`/test failure capture for 375, 640, 750, 1264, and 1280 widths.

## Related specs

- `.trellis/spec/frontend/quality-guidelines.md`
- `.trellis/spec/frontend/component-guidelines.md`
- `.trellis/tasks/archive/2026-12/12-15-xingguo-f25ccdb-review/review.md`
- `.trellis/tasks/archive/2026-12/12-15-xingguo-f25ccdb-review/evidence.md`

## Caveats / Not Found

- The reference PNG is local temporary material. It was not added to the repository, and no public URL or machine-readable design specification was found.
- Existing tests establish geometry and focus behavior but do not establish visual similarity. A real golden comparison requires a deterministic Flutter renderer and a baseline image fixture, which are unavailable in the current machine because Dart/Flutter SDKs are not installed.
- No screenshot evidence for detail, player, search, or category pages was found. I2 should make claims about those pages only after adding local fixtures or explicit measurement tests.
- This research did not modify application code or public/private repository contents.
