# 全量状态复审设计

## 证据来源

- 私有仓库：当前 checkout、`origin/main`、GitHub Actions runs。
- 公开仓库：`RongleXie/xingyu-theater-public` 当前远端与最新 Actions run。
- 本地公开 staging：用于 allowlist、mirror verifier 和 fingerprint 的只读核对。
- 工作区文件系统：用于列举当前存在的发布包、缓存、分析材料和未跟踪路径。

## 判定方法

- 代码能力需要源码和对应测试，宽泛能力不能由单个单元测试代替。
- CI 能力以同一提交的 job/step 结果为准。
- 双仓同步分成 git commit identity、允许范围文件集、字节规范化比较和源码 fingerprint 四项。
- 文件存在不代表是有效发布产物，需检查 manifest、哈希和对应 CI artifact。
- 设备验收不能由 CI 构建成功替代。

## 风险边界

- 不触碰已有用户文件和未跟踪工具材料。
- 只运行只读命令或写入任务目录的报告操作。
- 如果证据过期、缺失或范围不足，将结论标记为部分证实或未证实。
