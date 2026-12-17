# Captured Hongguo metadata

These JSON fixtures retain the identity fields read from public detail and first episode pages on December 17, 2026 at 06:03 UTC. Collection used ordinary HTTPS with the application's existing request headers. It did not use cookies, accounts, computed signatures or JavaScript execution.

| Series ID | Structured detail type | Published total | Retained episode entries |
| --- | --- | --- | --- |
| 7717682679008742424 | TVSeason | 191 | First three |
| 7714345386122431512 | TVSeries | 79 | First three |

Detail fixtures preserve the original declared total while retaining only the first three explicit episode entries. The live response for the TVSeason listed five episodes at collection time. These small fixtures deliberately do not represent a complete series or a stable live episode count. Preview fixtures retain the explicit same-series first episode identity and its public `contentUrl` for adapter tests. No media bytes, full pages, account values or challenge implementation are included.

`challenge.html` is a synthetic reduction of the challenge markers observed earlier on the same day. The dummy value `fixture` is test data. Tests read the HTML as a string and never execute its script.

The detail and player response SHA-256 values for the captured requests are recorded below. They identify the source HTML, whose unrelated content and scripts are omitted from these fixtures.

| Series ID | Detail HTML SHA-256 | Player HTML SHA-256 |
| --- | --- | --- |
| 7717682679008742424 | a926f41bf9b1b095e01256f20c4d76576c412e5357852c31b319d16465b25874 | 5fb62f395aa2fe908c560e336eb3f765d6344298f515d3a45fc25bb814137948 |
| 7714345386122431512 | 9045a6c95a2f468fc81276b82d54e0c1de0c58bba47f1231a3b18d8c93e7df06 | 9506a084d1e513048473e3f4cbe7fee0ace23e2049940b854d08afb4b642352e |

Run `flutter test --no-pub test/hongguo_captured_test.dart test/hongguo_test.dart` from `app`. The captured tests make no network requests. Live availability, HTTP Range and native decoding remain separate checks.
