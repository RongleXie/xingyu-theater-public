# Windows library persistence and playback resilience

## Goal
Keep playable media available when personal storage fails. Preserve progress across an ordinary Windows close and relaunch when storage works. Make temporary progress visible to the viewer.

## Background
The earlier diagnostic captured OS error 5 opening the lock in an isolated profile. The current build shows a general access warning. Neither observation identifies the exact cause on a normal desktop launch. The old Windows release check used distinct directories for fresh and legacy runs.

## Requirements and acceptance

- R1 P0. A session write currently precedes decoder creation (app/lib/catalog.dart:596–613, app/lib/playback.dart:354–385). After healthy startup, block the lock or temporary write in a disposable profile. Selection must still play, show a temporary progress warning and support same-window resume. Release the obstruction and verify that temporary updates never overwrite another window's records. Preserve retry for failed saves of existing disk sessions and respect newer schemas.
- R2 P1. Only startup bounds lock contention (app/lib/catalog.dart:368–396). Exercise early release and persistent competition at runtime. Early release succeeds and sustained contention returns control after the bounded retry window. No late write may run after timeout. Distinguish access denied, lock conflict and other failures with operation and numeric error where available (app/lib/bootstrap.dart:42–52). Omit profile paths and private contents.
- R3 P1. Closing the window lacks an awaited final checkpoint (app/lib/main.dart:301–325, app/lib/playback.dart:493–524). During ordinary Windows exit, wait within a deadline for the last sampled progress and pending changes. Verify normal close between periodic saves, delayed saves and failed storage. Closing a blocked window must finish within a finite time.
- R4 P1. Extend app/tool/check_release.py:85–118 to start another process against the same disposable profile. Prove that playback resumes from the saved position and advances. Verify fresh and legacy data, including preservation of history, favorites and unrelated progress. Report local results separately from private CI.

## Constraints and exclusions
Use the existing SDK and private CI. Use synthetic test files only. Preserve the real profile, its permissions, lock files, storage location and schema. No system installation, device testing, content source or unrelated UI changes. Forced process termination and power loss cannot guarantee final saves.

## 验收记录

- 提交 d550ef2 的 Windows 与 Android CI 均成功。Windows 发行检查保存了空片库和 v1 片库的关窗进度并完成跨进程续播，联网回归通过 Blender 两段视频和红果首集试看的推进、暂停、返回与恢复。
- 本机旧片库复测将第 10 秒保存到第 12 秒，重启后推进到第 17 秒，历史、追剧、收藏和预约保持不变。
- 锁短暂占用时关窗保存成功，持续占用时保留原文件并在有限时间内退出。
- 系统临时目录复现了 OS 错误 5，真实片库哈希未变，未修改系统设置。
