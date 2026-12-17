# 执行计划

## R0

1. Actions 预算恢复后运行私有当前 HEAD。
2. 已记录私有运行 `49980690624` 未启动 steps，阻断原因为 GitHub 账户近期付款失败或支出限额。
3. 清点并归档过期 Trellis 任务。
4. 已复核公开镜像敏感信息和 allowlist，确认仅应用、workflow 和发布说明。

## R1

1. 已复核 live workflow `49988446205` 第二次尝试，记录真实应用解析及原生播放结果。
2. 使用 `research/` 内的最小字段 fixture，补齐 TVSeries、TVSeason、历史挑战、错剧和无试看回归。
3. 现有解析器通过两个恢复样本契约，保留身份与媒体校验，无生产代码改动。
4. 运行格式、分析、离线测试和 live 测试。

## R2

1. 以同一提交运行完整构建。
2. 核对 Android、Windows manifest 和 SHA-256。
3. 获得设备后记录 Android、Windows 和鸿蒙浏览器验收。

候选产物先从公开 workflow `49980850463` 下载到已忽略的 dist 目录，逐项核对 manifest 的源码提交、run、锁文件摘要与所有文件 SHA-256。Android 核对 ELF ABI、打包资源和 CI 的签名报告，Windows 核对 PE x64、文件清单和文本换行差异。联网候选运行成功后按同样方法验其产物，不混用两次运行的身份。

## R3

1. 在现有公开 CI 中固定 renderer、字体和确定性数据，复用现有 Flutter 环境生成及验证基准图。
2. 已增加独立 golden 组件测试与测试 fixture，覆盖本地及默认红果首页的正常、加载和失败状态，尺寸为 1264×681、1280×720 与 750×404。候选图待 CI 生成。
3. 增加本地详情、红果详情和无试看状态的基准，固定帧时间、焦点、海报响应和临时片库。
4. 已在现有 workflow 增加手动基准生成与失败图片上传，默认运行只比较，记录 Flutter revision 和字体摘要。
5. 查看候选图并提交基准后，连续两次运行不更新基准的检查。保留已有几何、焦点、源选择和远控回归。
6. 本任务已进入 in_progress。完成实现审查后运行公开 CI，保留基准图生成和两次比较的证据，再进入提交与归档。

## 每批验证

- `git diff --check`
- `node app/tool/check_remote_search.mjs`
- Dart format、Flutter analyze、Flutter test
- 对应 CI workflow、产物和设备记录
