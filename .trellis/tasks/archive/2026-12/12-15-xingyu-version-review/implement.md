# 只读核对顺序

1. R1 用 git rev-parse HEAD、git diff --stat d550ef2 HEAD 和归档记录确定范围。
2. R1 沿 app/lib、遥控页面、平台配置和对应测试复核主流程及异步边界，重点查看 playback.dart、catalog.dart 和 main.dart。
3. R2 用 gh run view 49494638595 核对提交、作业和日志，检查 dist/143b67a 清单与文件。
4. R3 核实两份独立意见，执行 omx quality-gates list --stage code-review --json，复查 git status，写入 review.md。
5. 交付缺陷定位、验证缺口和优先次序。如进入产品修复，另行确认修复范围、验收及实施授权。本次无需启动开发。
