# 执行计划

## A. 复审基线

1. 使用 current-review.md 作为当前证据基线，记录当前私有 HEAD、本地应用源码指纹、公开镜像提交、CI 运行、产物哈希、OHOS 和未跟踪文件边界。
2. 不清理既有归档、Trellis 文件或 .artifacts/，不改仓库可见性，不推送。

## B. 追剧更新模型与持久化

1. 确认可从详情响应稳定取得已列分集号，扩展必要模型且保留剧号身份校验。
2. 增加 profile 隔离的最后成功分集快照和已读分集位置。优先复用 Library 串行化和锁机制。
3. 覆盖首次数据、旧数据读取、同一剧多窗口并发更新和损坏/不可用状态。

## C. 追剧更新交互

1. 在已有追剧页加入应用内新增集数提示、上次刷新状态、手动刷新和失败重试。
2. 网络请求只在进入追剧页或用户主动刷新时发起，并发有界。
3. 打开验证通过的详情后，将该剧已读位置推进到已列出的最新分集。
4. 保留现有 TV 焦点、键盘操作、页面返回焦点和小分辨率布局。

## D. 质量检查

1. 运行 dart format --output=none --set-exit-if-changed lib test integration_test。
2. 运行 flutter analyze --no-pub 和 flutter test --no-pub。
3. 检查视觉 golden，必要时先在公开 CI 生成候选，再审阅 PNG 和 metadata。
4. 运行公开 CI 的 Windows playback 和 Android/Windows release-pair 校验。根据是否需要验证上游实时源决定是否加跑 live=true。
5. 复核 release manifest 的提交、run ID 和所有 SHA-256。

## E. 后续迭代登记

1. 更新包下载和安装在发行地址、签名验证和平台包格式确定前继续标记为未完成。
2. 弹幕在数据来源及授权确认前保持不可用状态。
3. OHOS 在签名和设备具备前保持阻塞，不用模板产物代替 HAP。
4. 公开镜像与私有仓库的提交边界保持不变。

## 风险文件

- app/lib/catalog.dart：片库字段、并发合并和兼容读取。
- app/lib/hongguo.dart：官网详情结构、剧号和分集校验。
- app/lib/hongguo_feed.dart、app/lib/discover.dart：追剧列表刷新和 UI 状态。
- app/test/catalog_test.dart、app/test/hongguo_test.dart、app/test/hongguo_widget_test.dart：存储、来源和焦点回归。
- .github/workflows/build.yml：作为验证入口保持现状，除非公开 CI 发现必要修复。

## 回退点

- 持久化字段或旁路文件可独立移除。对未知字段应采用向后兼容读取。
- 若实时详情更新失败，旧缓存继续显示并可回滚新增 UI，不得使本地片库或播放受影响。
