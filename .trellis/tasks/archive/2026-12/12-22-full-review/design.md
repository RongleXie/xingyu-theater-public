# 完整复审技术方案

## Review boundaries

审查按六条证据链进行。源码和测试、仓库边界、公开 CI、构建产物、运行时代理与数据隔离、平台能力分别取证，最后合并为风险矩阵。

## Evidence flow

```text
Git HEAD / remotes
  -> tracked and untracked boundary
  -> source and test inventory
  -> CI runs and artifacts
  -> manifest hashes and commit identity
  -> runtime wiring and capability reachability
  -> findings ranked by release impact
```

## Review contracts

- A CI result is valid only when its headSha matches the artifact manifest commit.
- A capability counts as implemented only when source, tests and a reachable runtime entry point all exist.
- A data model with unit tests but no startup, UI or service integration is recorded as partial.
- A platform package boundary or manifest example is not evidence of a native platform build.
- A proxy feature is complete only when metadata, poster, download and media playback use the same profile policy and failures do not silently fall back to direct access.

## Risk classification

- P0 blocker. Build, startup, playback, data loss, credential exposure or release identity failure.
- P1 high. A core user path or supported platform is incomplete or weakly verified.
- P2 medium. Capability is partial, operational wiring is missing, or evidence is limited to CI/model tests.
- P3 low. Documentation, cleanup or follow-up quality issue.

## Compatibility and rollback

本轮不改代码。若发现阻断问题，只记录最小修复范围和回滚点。已下载 artifact 保留在 .artifacts/50947634811/ 作为复审输入，不纳入应用提交。
