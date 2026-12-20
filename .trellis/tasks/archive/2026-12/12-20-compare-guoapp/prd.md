# xingguo 与 guoapp 功能差距分析

## Goal

只读对比星屿剧场与 guoapp 的功能、页面、数据源、播放和测试覆盖

## Confirmed scope

- 对比用户可见功能、平台覆盖、站源与内容模型、播放能力、数据持久化、运维能力和测试入口。
- 以当前工作区源码和项目文档为依据，区分已实现、部分覆盖和未发现实现。
- 产出功能差距矩阵、优先级建议和适合 `xingguo` 的分阶段补齐顺序。
- 本轮只读分析，不修改任一项目源码、配置或远端仓库。

## Acceptance Criteria

- [ ] 报告覆盖发现/搜索、详情/选集、播放、追剧与历史、下载、站源、用户/备份、遥控、平台和运维。
- [ ] 每项差距包含两个项目的源码或文档证据路径。
- [ ] 报告区分直接可迁移能力和需要改变产品定位的能力。
- [ ] 给出 P0、P1、P2 的后续迭代建议。

## Evidence roots

- `xingguo/app/README.md`、`xingguo/README.md`、`xingguo/app/lib/`
- `guoapp/README.md`、`guoapp/docs/feature-inventory.md`、`guoapp/lib/`
