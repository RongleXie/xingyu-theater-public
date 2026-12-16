# 星屿剧场 1.0.0 内测优化验收

2026-12-13　[GitHub Actions 49121373933](https://github.com/RongleXie/xingyu-theater/actions/runs/49121373933) 两项成功。基线 e83ca6b，实施 1075cdd，最终提交 22588aada3deeb3f0bb1d3ba9d4adbc01c2345e2。仅使用现有环境和私有 CI。

## 审查问题复核

|编号|改动与证据|
|---|---|
|01|片库同路径串行，独立锁保护重新读取、合并与替换。两客户端交错保存后保留收藏、进度、预约和搜索。Windows 另用四个 Dart 隔离区并发写入，共 48 条全部保留。未用两个独立桌面进程复测。|
|02|切集共享前一个播放器的释放任务。延迟释放和释放失败用例均通过，连续选集未出现新旧实例重叠。|
|03|退出后保留失败记录和重试入口。模拟写入失败后恢复存储，重试写入第 3 秒，错误消失。|
|04|恢复播放后重置控制条计时。长暂停后经手机命令或触控恢复，等待 7 秒，控制条均已隐藏。|
|05|Windows 无适配器、输出为空或垂直同步失败时采用 16 ms 定时等待。Server 2022 x64 Hyper-V 的 Debug 测试设置 XINGYU_TEST_NO_DISPLAY=1，三次 WARP 和媒体引擎均成功，完成换集和退出。|
|06|五次连续网络错误后停止重连并引导扫码。Chrome 触控模拟验证短暂断网恢复、离线断开、超限退出。服务测试覆盖过期与撤销。|
|07|手机按 phase 与 error 展示加载、播放、暂停和失败。注入加载和失败状态后验证禁用与重试。播放回调为模拟。|
|08|五向键左右切推荐，确认进入选集并可返回。首页几何回归和渲染通过。调整横幅、海报题字、选集焦点及播放遮罩。只有首页有同版本参考，仍有摄影构图与素材差异。|
|09|版本 2 片库读写抛 NewerLibraryVersion，文件内容和路径不变，界面提示升级。|
|10|原生测试注入临时片库，断言自然走时 1–3 秒、暂停、快进到 6–9 秒、播放、换集、重挂应用和续播。两次卸载后都验证磁盘进度。初始化失败和解码错误后的重试由模拟后端测试覆盖。|

## 构建与回归

- Flutter 3.50.3，Dart 3.14.3。锁定依赖离线解析、12 个 Dart 文件格式、静态分析、35 项正式测试及 7 项原审查探针通过。回环 Dart RemoteServer 与 390×844 Chrome 验证配对、六栏、海报、搜索、选集、暂停、切集、刷新及断开。
- 上次运行 49119240692 中 Windows 退出后异步写入与目录清理竞争，系统错误 32。22588aa 让同路径重读排在写入和释放文件锁之后，仍要求临时目录删除成功。未屏蔽错误。最新 Windows 作业 151103219588 在 Release 实际启动并用按键导航，保存第 5 和 10 秒进度后正常退出。Debug 依次打开 dawn、dusk、dawn 三段播放输入。Android 作业 151103219935 验证两份 APK 及包内资源。
- Android 包名 studio.xingyu.xingyu，最低 API 24，目标 API 36。两包 v2 签名通过，证书为 Android Debug，仅限内测。证书 SHA-256 为 5bca1f03f53eb34c90f1bd885a74a48acac26400f294790a282bb344e90bb527。

|文件或 GitHub 产物|版本码或压缩包字节数|SHA-256|
|---|---:|---|
|app-armeabi-v7a-release.apk|1001|cd92f2f5ca9ec5c1dcc1e4a9b73c0b4c6aa61936ae19eed3d30169bd49c4e1bd|
|app-arm64-v8a-release.apk|2001|f8a5d03bbf839edf82bc616fcd5b121c8108fbeeb1d5477176f7aa6f57ac8f9b|
|[android-internal 16680080066](https://github.com/RongleXie/xingyu-theater/actions/runs/49121373933/artifacts/16680080066)|63270383|fd149f0c59d61208c76cfb7ab97aab930c26ab407754e5806c3f27ddd59dd7cf|
|[windows-x64 16679013445](https://github.com/RongleXie/xingyu-theater/actions/runs/49121373933/artifacts/16679013445)|34983270|0936ac141f62b8662ac8665d5e2bae299a853bbb9c09c46e56100d298c6ef59c|

压缩包摘要来自 GitHub，APK 摘要来自 CI。复核材料位于工作区 .toolchain 下的 22588aa-win.log、22588aa-android.log、22588aa-artifacts.json、22588aa-lock.log、opt-final-tests.log、opt-final-probes.log 和 opt-render.log。界面对照在 dist/visual/compare.html。

## 设备范围

8 部离线示例剧目共用 3 段原创样片。未进行 ARM32 和 ARM64 真机播放、实体电视和手机同网联动、独立 Windows 硬件的图像及音频验收。父任务 AC4、AC5 的实体设备部分保留待验。仅本次审查整改子任务完成。
