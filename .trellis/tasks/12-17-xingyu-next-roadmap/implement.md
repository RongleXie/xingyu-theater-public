# 执行计划

## R0

1. Actions 预算恢复后运行私有当前 HEAD。
2. 记录 job steps、产物清单和失败阶段。
3. 清点并归档过期 Trellis 任务。
4. 复核公开镜像敏感信息和 allowlist。

## R1

1. 等待稳定公开详情来源或官方结构化页面。
2. 保存脱敏 fixture，区分挑战页、旧结构、当前结构、错剧和无试看。
3. 更新 HongguoSource 和 live 检查。
4. 运行格式、分析、离线测试和 live 测试。

## R2

1. 以同一提交运行完整构建。
2. 核对 Android、Windows manifest 和 SHA-256。
3. 获得设备后记录 Android、Windows 和鸿蒙浏览器验收。

## R3

1. 固定 renderer、字体和确定性数据。
2. 建立首页 1264×681 golden。
3. 扩展其他尺寸和详情关键状态。
4. 设定像素容差和更新审核规则。

## 每批验证

- `git diff --check`
- `node app/tool/check_remote_search.mjs`
- Dart format、Flutter analyze、Flutter test
- 对应 CI workflow、产物和设备记录
