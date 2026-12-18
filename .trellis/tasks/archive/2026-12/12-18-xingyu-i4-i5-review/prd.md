# 星屿剧场 I4-I5 完整复审

## Goal

只读复核 I4/I5 当前实现、双仓同步、公开 CI、release-pair 产物、视觉基准、红果边界和剩余风险。

## Scope

- 核对私有和公开 main 的提交、应用 allowlist、source fingerprint 与工作树。
- 核对 I5 续播/从头播放、owner-scoped reset、迟到保存隔离和新增测试。
- 核对 I4 workflow、public snapshot check、source fingerprint、manifest 和 release-pair job。
- 核对最新公开 CI 的 format、analyze、offline、golden、Android、Windows 和 release-pair 步骤。
- 核对 fixture、21 张 golden、manifest 和未完成设备/账务风险。

## Out of scope

- 不修改应用代码，不安装系统组件，不推送，不连接设备。
- 不把 CI 证据写成 Android、鸿蒙或本机 Windows 实机验收。
- 不把 golden 写成原版客户端逐像素证明。

## Acceptance criteria

- [x] I4/I5 代码和测试覆盖关系有证据。
- [x] 私有与公开应用 allowlist、source fingerprint 和 workflow 差异有结论。
- [x] 最新公开 CI run `50164542042` 和所有关键 job 均通过。
- [x] release-pair manifest、ABI/PE、哈希和同源指纹有结论。
- [x] 红果、golden、私有账务和设备风险有分级结论。
- [x] 复审报告写入本任务并明确哪些事项仍未完成。

## Evidence commands

- `git diff --check`
- `node app/tool/check_remote_search.mjs`
- Python tool/test checks
- `gh run view <run> --repo RongleXie/xingyu-theater-public`
- release manifest and source fingerprint verification

## Open questions

无阻塞产品决策。详细复审结果见 `review.md`。
