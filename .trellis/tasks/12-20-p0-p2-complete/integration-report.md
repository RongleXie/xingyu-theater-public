# P0-P2 integration report

审查日期：2026-12-21

## 已落地

- P0 提供共享媒体计划、在线剧集 source/season 元数据、下载任务持久化、HTTP 下载、暂停取消、Range 续传、路径边界、片库导出导入和旧片库迁移。
- P1 提供 source adapter、Blender 公共片库适配器、离线第二站源 fixture、线路/分季模型、详情页线路与分季控件、媒体 headers、下一集预加载和系统播放命令。
- P2 提供 profile 文件、按用户隔离片库、管理员创建和编辑普通用户、站源白名单、下载权限、诊断脱敏、更新清单验证、代理设置、崩溃证据、远程开关解析、弹幕解析、追剧通知模型、片头片尾跳过、观看统计和 OHOS 发布清单验证。

## 验证

- Dart format 已覆盖本轮修改的 Dart 文件。
- git diff --check 通过。
- python -m pytest -q app/test/verify_platform_manifest_test.py 通过。
- python -m compileall -q app/tool app/test 通过。
- dart analyze 可验证纯 Dart 模块，Flutter 依赖包无法解析。

## 外部验证

- 当前环境没有 Flutter CLI。package_config.json 指向 C:/Users/Rong/AppData/Local/XingyuBuild/flutter，但该目录只保留 packages/，没有 Flutter executable、engine 或完整 SDK。
- Android SDK、Visual Studio C++ Build Tools、OHOS SDK/DevEco 和 Android、Windows、鸿蒙真机均未在当前环境完成验证。
- 公开 CI 需要运行 Flutter format、analyze、offline tests、golden、Android build、Windows build 和 release-pair。OHOS 需要在指定工具链中生成 HAP 后运行 manifest verifier。

## 剩余工作

- 代理、崩溃证据、远程开关、弹幕、追剧通知和更新清单目前已具备数据层，尚未接入完整的网络服务、系统通知或安装器。
- PiP、投屏、后台音频和 OHOS 原生播放器仍然是明确的 unsupported capability。
- P1 手机/平板/TV 专门布局、焦点和 golden 需要公开 CI 或设备验收。
