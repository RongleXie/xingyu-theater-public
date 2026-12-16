# Windows 启动黑屏与个人片库读取失败修复

## Goal

修复 Windows 读取个人片库失败时无法进入首页的问题，保护原数据并验证发行版

## Requirements

- Enter the home page and allow playback when personal storage is unavailable. Clearly indicate session-only changes.
- Preserve existing favorites, progress and version compatibility. Never overwrite newer files or failed backups. Do not use the real user profile for write tests.

## Acceptance Criteria

- Fresh and v1 profiles load normally. Invalid JSON remains recoverable from its backup.
- Unavailable storage and newer schemas allow home, playback and temporary progress without touching originals.
- Validate on Windows using the existing SDK and private CI. No system installs or phone tests.

## Notes

- Keep `prd.md` focused on requirements, constraints, and acceptance criteria.
- Lightweight tasks can remain PRD-only.
- For complex tasks, add `design.md` for technical design and `implement.md` for execution planning before `task.py start`.
