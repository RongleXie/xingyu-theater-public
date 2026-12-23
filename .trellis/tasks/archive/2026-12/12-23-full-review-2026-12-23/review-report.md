# 产物哈希核验补记

核验日期：2026-12-23

## 本地哈希结果

对本地现存的 `.artifacts/51096523185/android-internal/release-manifest.json` 和 `.artifacts/51096523185/windows-x64/release-manifest.json`，按每份 manifest 的 `sha256` 键逐项重算文件 SHA-256。共核验 35 个文件，35 个匹配、0 个缺失或不匹配。两份 manifest 都指向公开提交 `e63a81fc168ea4b4ffd65b0e7621ebf6805217fe` 和运行 `51096523185`。

此前一次 PowerShell 检查枚举了对象适配器属性，把集合元数据误报成文件路径，随后一次修正尝试又遇到 `Split-Path` 参数集错误。这两次输出都没有构成文件哈希不匹配证据。以上述按 `sha256` 实际键迭代的结果为准。

## CI 产物来源

- 运行 `51096523185` 在提交 `e63a81f` 上通过常规检查、Android 与 Windows 构建和 release-pair 校验。本地 35 项哈希核验针对该运行已下载的产物。
- 运行 `51104056753` 也在提交 `e63a81f` 上通过，且启用了 `live=true`。Linux job 通过分析、离线与视觉检查并生成 Android 产物；Windows job 生成 Windows 产物，并通过 Windows 播放器、Blender、红果首集试看、HTTPS 播放与续播检查。该运行的 release-pair 校验通过。
- 两次运行验证的是同一应用提交。`51104056753` 的 live 检查结果来自 Windows job，而该运行的 Android 产物来自 Linux job。两者各自的产物由相应 job 构建，不能将 live 检查描述成 Android 设备播放证据。

本补记未重新下载或替换产物，也未重新运行 CI。
