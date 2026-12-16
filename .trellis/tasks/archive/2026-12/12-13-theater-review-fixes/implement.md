# 执行及验证
1. 修复同路径写入、新版本、释放、进度及图形兼容并补测试。
2. 联调手机网页与播放器，增加 TV 导航，改进视觉并重新渲染。
3. 隔离设备测试，增加原生走时和恢复验证。运行 flutter pub get --enforce-lockfile --offline、dart format、flutter analyze --no-pub、flutter test --no-pub，重跑审查探针和浏览器联调。
4. 核对差异与允许上传清单，推送私库，跟到两端 CI 终态。保存验证记录并区分模拟和实机证据。
