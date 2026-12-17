# F1 红果详情兼容研究记录

## 当前响应

2026-12-17 对公开详情 URL 进行只读请求，使用现有 HongguoSource 的 User-Agent、Accept 和 HTTPS 请求方式。响应约 72 KB，内容为 HTML 空 body 加两段脚本。

响应特征包括：

- 不包含 `application/ld+json`。
- 不包含 `TVSeries`、`TVEpisode`、`contentUrl` 或可解析的详情字段。
- 不包含可审计的 `/api/`、详情接口或试看地址。
- 脚本调用 `window.byted_acrawler`，设置 `__ac_signature`，然后执行 `window.location.reload()`。

## 结论

这是反爬挑战响应，不是当前页面结构化详情。现有纯 HTTP 客户端无法从该响应得到合法剧目详情或首集试看地址。当前不能安全推断新的详情接口，也不能把挑战脚本当作详情数据解析。

## 处理决定

- 保留现有严格剧号、剧名、集号和媒体地址校验。
- 不通过放宽 `HongguoStructureError` 或跳过校验来恢复 live。
- 不在应用中加入 Cookie、账号、签名计算或浏览器自动化。
- F1 暂停在研究阶段，等待允许的公开接口、官方结构化页面或明确的浏览器验证方案。

## 后续输入

需要一个稳定、公开且无需绕过访问控制的数据来源，才能继续实现 F1 适配器和 live fixture。
