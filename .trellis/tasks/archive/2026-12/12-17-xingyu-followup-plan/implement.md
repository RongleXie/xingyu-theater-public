# 执行计划

## F0

1. 检查 GitHub Actions 额度、预算和当前私有 HEAD。
2. 重跑私有 workflow，记录 job 是否真正启动。
3. 清点 `.trellis/tasks/` 中的活动任务，归档已完成任务。
4. 复核公开镜像 allowlist 和敏感信息扫描。

## F1

1. 保存当前官网榜单和详情响应的脱敏合成 fixture。
2. 定位脚本页面调用的详情和试看数据接口。
3. 增加旧结构、当前结构、错剧、无试看和 Range 响应 fixture。
4. 实现解析适配器和错误分类。
5. 运行 `dart format`、`flutter analyze`、离线测试、红果 live 检查。

当前研究结论记录在 `f1-research.md`。在获得稳定公开数据来源前，不修改 HongguoSource 解析器。

## F2

1. 用通过 F1 的提交运行私有完整 workflow。
2. 下载 Android 和 Windows 产物，核对 manifest 和 SHA-256。
3. 记录 Windows 默认红果冷启动和缓存重开。
4. 有设备后完成 Android 和鸿蒙浏览器遥控验收。

## F3

1. 固定 renderer、字体、窗口尺寸和确定性数据。
2. 建立首页 `1264×681` golden。
3. 扩展 `1280×720`、窄横屏和详情关键状态。
4. 设定像素容差和 golden 更新审查规则。

## 每批验证

- `git diff --check`
- `node app/tool/check_remote_search.mjs`
- Dart format、Flutter analyze、Flutter test
- 对应 CI workflow 和产物证据
- 任何 live 失败都记录原始阶段、HTTP 状态、结构错误和是否触及媒体地址
