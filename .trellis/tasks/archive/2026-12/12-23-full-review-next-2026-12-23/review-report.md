# 复审交付报告

日期：2026-12-24

## 已完成

- 追剧更新视觉测试覆盖 empty、loading、cached failure、cold failure、badge 五种状态。
- 每种状态覆盖 1264×681、1280×720、750×404，共 15 张 PNG。
- 使用固定字体、固定 poster client、临时片库和禁止原生 decoder 工厂。
- 视觉专用 CI `51357017270` 成功生成、比较并上传候选 PNG。
- 人工审阅五种状态的 1264×681 PNG，确认徽标、状态文案、缓存失败保留、重试按钮和刷新焦点。
- 普通视觉 CI `51370961263` 在 `update_goldens=false` 下成功比较已提交基准。
- 完整公开构建 `51371940471` 成功通过 Ubuntu、Windows 和 `verify-release-pair`。Android 与 Windows manifest 指向同一 head、run 和源码指纹。本地复核 APK 两个文件及 Windows 33 个 manifest 文件，共 35 个 SHA-256 全部匹配。
- 私有实施分支 `feat/follow-update-inbox-12-23` 已推送。公开冲突 PR #1 已关闭，清洁 PR #2 已 squash merge 到 main。main merge commit 为 `46855d4f90a116029f70779306d2d7b01147e51d`，最终 main CI `51398218928` 的 Ubuntu、Windows 和 release-pair 均通过。
- 最终 main artifacts：Android `17691705606`，Windows `17690852525`，visual evidence `17691670014`。两个 manifest 指向最终 main commit 和 run。源码指纹均为 `71727c1d7e7a50741bee62db26c2d648e771ae6ec47ddc7befc982638f58027a`，35 个 manifest 文件 SHA-256 全部本地核验通过。
- 最后的确定性测试修正已通过专用视觉运行 `51441622299`，并 squash merge 到公开 main，提交 `9efb4d342b7271c26d7ade9c7107e37d2d742e75`。最终 main 构建 `51444574970` 的 Ubuntu、Windows 和 release-pair 均通过。
- 最终 main artifacts：Android `17691705606`，Windows `17690852525`，visual evidence `17691670014`。本地 artifact SHA-256 清单和下载包哈希待最终下载后补入。
- Windows 启动片库清理竞态已补充卸载和队列等待，最终 Windows job 通过。

## 交付证据

- 公开候选 head：`8502a2f8274c31e32c470133475d9755084df0ed`。
- 视觉生成 artifact：`following-visual-baselines`，运行 `51357017270`。
- 完整构建 artifact IDs：Android `17677649946`，Windows `17677808974`，visual evidence `17678883975`。
- Android/Windows manifests 的 `sourceTreeSha256` 均为 `71727c1d7e7a50741bee62db26c2d648e771ae6ec47ddc7befc982638f58027a`。
- 公开主分支既有稳定基线：提交 `65351e050acfed6e971b5438438415da7fa1c2af`，运行 `51243996615`，35 个文件哈希已在前一轮本地核验。
- 私有主仓仍为 `920ab3ccf75ad95241a0604bde66a45a564d7e66`，私有 Actions 额度仍是外部阻塞。

## 未完成边界

OHOS HAP、鸿蒙真机、更新包安装、弹幕源和叠加层、系统通知、生产远程开关仍未完成。本轮没有用示例 manifest、模型测试或视觉 fixture 代替这些平台证据。

## 限制

本机没有匹配项目锁定版本的 Flutter SDK，Flutter 验证依赖公开 CI。最终 main Android 和 Windows artifact 已下载，本地复核 35 个 manifest 文件哈希通过。
