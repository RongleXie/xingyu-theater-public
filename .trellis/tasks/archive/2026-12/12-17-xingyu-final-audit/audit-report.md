# 再次完整复审报告

## 总结

当前私有主仓库与远端同步到 `502b344`。前三批应用代码保持在主分支，公开镜像最近非 live workflow 成功。CI 并发取消已经生效，普通重复运行可以节省 Actions 时间。完整发布仍被私有账户额度、红果详情反爬挑战和设备验收阻断。

## 已验证

- `git diff --check` 通过。
- `node app/tool/check_remote_search.mjs` 通过。
- 私有 HEAD 与 `origin/main` 都是 `502b344`。
- 公开运行 `49946376132` 成功，提交 `13943bc`。
- 公开成功运行通过 Flutter 依赖、Dart format、Flutter analyze、全部离线测试、遥控搜索、Android 双 ABI、Windows 发布包和 Windows 播放器。
- 公开运行 `49946271165` 被并发策略取消，说明新 workflow 会取消同一分支的旧运行。
- 当前没有活动 Trellis 任务。

## 高优先级阻断

### 私有 Actions

最新私有运行 `49945927137` 使用 `502b344`，Ubuntu 和 Windows jobs 都在第一个 step 前失败，步骤列表为空。该状态与账户 Actions 配额或预算限制一致，不能作为代码测试失败结论。

### 红果详情 live

当前官网详情请求返回反爬挑战页。响应包含 `window.byted_acrawler`、`__ac_signature` 和 `window.location.reload()`，不包含结构化详情、详情接口或试看地址。F1 不能通过放宽校验或绕过访问控制完成。

### 设备验收

Android 只有 CI 构建证据，鸿蒙只有计划，没有 Android 实机、鸿蒙设备或鸿蒙浏览器遥控记录。

## 中优先级

- I2 仍是布局和状态验证，没有固定 renderer 的 pixel golden。
- 本机没有 Flutter SDK，`render_local_test.dart` 已修正临时片库生命周期，但尚未生成 golden 图片。
- 未跟踪内容仍包含 Trellis 运行环境、代理配置、工作区资料和本地分析报告。这些未同步到公开镜像。

## 代码与仓库判断

- 当前应用代码没有新增未提交改动。
- 私有源仓库和公开镜像提交链分开，公开镜像保持清理快照。
- 工作流并发控制只新增 `concurrency`，没有删除或放宽构建、分析、测试、播放器和 live 步骤。
- 红果源仍保存稳定剧目摘要和标识，不保存媒体地址。

## 后续优先级

1. Actions 预算恢复后重新运行私有 `502b344`。
2. 获得稳定公开红果详情来源后继续 F1。
3. 获得设备后执行 Android、Windows 和鸿蒙浏览器验收。
4. 在可用 Flutter renderer 后生成首页和详情 golden。
