# Release readiness report

审查日期：2026-12-19

## Baseline

- 当前分支：`main`
- 当前 HEAD：`9a52ea3`
- `origin/main`：`2a13375`
- 本地状态：主分支领先 6 个仅含审查记录和 Trellis 工作区材料的提交。
- 最新公开 CI：`50341089344`，提交 `8ebc78238d98d79a0cc2c875a55418ab4f3ae8e7`，结果为 success。
- 最新私有 CI：`50330847986`，因 GitHub 账户付款或 spending limit 在作业启动前阻塞。
- 双仓源码指纹：`6ba3c29911f03e0f8660d22e23aefdafb428fdac9d940538ac2e71c73d5040d9`。
- 交付镜像检查历史结果：`private_files=82`、`public_files=81`、`byte_differences=[]`。

## Deleted local historical materials

The following paths were verified inside the repository root and deleted after the baseline checks. They were untracked historical materials without a current release manifest.

| Path | Type | Files | Bytes |
| --- | --- | ---: | ---: |
| `星果短剧-0.43.111-安卓7.0-arm64.apk` | file | 1 | 44,765,710 |
| `星果短剧-0.43.111-arm32.apk` | file | 1 | 26,345,927 |
| `星果短剧-0.29.63.exe` | file | 1 | 42,694,079 |
| `星果短剧-0.29.64.exe` | file | 1 | 42,694,079 |
| `dist` | directory | 233 | 792,059,693 |
| `.toolchain` | directory | 196 | 198,405,048 |

The six targets are absent after deletion. Recovery requires an external backup because no copy was retained in the repository.

## Verification

- `python -m compileall -q app/tool` passed after deletion.
- `git diff --check` passed.
- The tracked application file count remains 150.
- The approved target absence check passed for all six paths.
- No public staging checkout was present in the workspace, so the public snapshot and mirror comparison were not rerun in this session. The last recorded results remain the successful checks in the full audit report.

## Repository boundaries

The private repository remains the source for Trellis, session records, and analysis materials. The public mirror remains the cleaned application snapshot. This cleanup removed only local historical artifacts and did not change `app`, `.github`, or public mirror content.

## Remaining acceptance items

- Android real-device validation remains deferred by project scope.
- HarmonyOS remote-device validation remains deferred.
- Windows manual interaction remains pending.
- Live Hongguo source validation remains a separate network-dependent check.
- Private CI must be rerun after the GitHub billing or spending-limit block is resolved.
- The latest public CI artifacts and release manifests remain the authoritative current build evidence.
