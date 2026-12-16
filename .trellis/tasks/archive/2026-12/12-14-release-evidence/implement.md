# 实施

1. 核对 P6 与父任务基线，检查工作流、tool 及文档。
2. 基于锁定工具链为发布包提供可复核的清单，单列授权内容接入与设备验收条件。
3. 验证核对 CI SHA、双 ABI、Windows x64、产物摘要和播放测试，缺少授权或实体设备时保持未验。
4. 在 app 执行 dart format、flutter analyze --no-pub、flutter test --no-pub，检查交叉影响并记录结果。
