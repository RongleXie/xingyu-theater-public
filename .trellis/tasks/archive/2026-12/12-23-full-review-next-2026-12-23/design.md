# 技术方案

## 方案边界

本轮只扩展现有视觉测试和交付记录，不改变追剧更新的数据契约。追剧更新状态由 HongguoFeed.followingUpdates 提供，测试通过临时 Library、可控 HongguoSource 和固定 poster client 构造状态。

## 视觉场景

新增专用 visual screen 或等价的 fixture state，至少包含以下状态。

- followingUpdatesEmpty。已追剧但尚未成功检查，显示检查提示。
- followingUpdatesLoading。详情请求挂起，显示检查中状态并禁用重复刷新。
- followingUpdatesFailedCached。已有成功快照后请求失败，保留旧徽标和重试操作。
- followingUpdatesFailedCold。首次请求失败，没有旧快照，显示可重试错误。
- followingUpdatesBadge。官网列出的新分集高于 seenThrough，显示卡片徽标和总数。

每个场景复用现有 _sizes、字体加载、海报 allowlist、固定 frame schedule 和 decoder 禁止工厂。测试需要验证状态语义和关键 finder，再执行 golden 比较。

## 发布检查记录

在任务报告中记录以下关系。

public HEAD
  -> workflow run headSha
  -> release manifest commit/run
  -> sourceTreeSha256
  -> local artifact SHA-256 verification

私有仓库只记录 HEAD 和 Actions 额度阻塞，不把私有 CI failure 解释为源码失败。公开镜像继续承担构建验证。

## 兼容和回滚

- 视觉基准失败只阻止 UI 交付，不改变运行时数据。
- 若新基准显示设计偏差，删除候选 PNG 和对应场景即可回滚，不触碰 HongguoFeed 数据。
- 发布记录为文档/任务证据，可以独立修订，不影响公开应用快照。

## 后续门槛

OHOS、更新安装、弹幕、系统通知和生产远程开关保持独立任务。它们需要平台或外部服务证据后才能进入实现设计。
