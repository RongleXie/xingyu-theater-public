# 红果八榜搜索与剧号直达验收记录

2026 年 12 月 14 日，提交 7c5f1d9be3c9a8fa4b48bba6de1383e8da61913d。私有仓库 RongleXie/xingyu-theater 的 Actions 运行 49288016921 成功。Windows 任务 151647759473，Android 任务 151647759906。

## 功能与限制

从「红果短剧」进入「八榜搜索」。保留四个热播榜，新增新剧、热搜、必看和收藏榜。实测每榜 20 条，去重后 109 部。剧名匹配限已加载榜单，按固定顺序显示，每批 24 部。可单独重试未加载榜单。

「剧号 / 链接」支持数字剧号及标准官网详情地址，独立于当前筛选。返回榜单时保留条件和焦点。详情区分总集数、可见分集和应用内首集试看。即使没有可用分集，仍可从已核实的详情进入官网。示例剧号 7714345386122431512 对应《与君朝朝赴明月》，共 79 集，官网列出 3 集。未接入私有模块，未取得红果全剧播放授权。其他集交由官网处理。

## 验证与证据

- 锁定依赖成功，格式检查通过，静态分析无问题，81 项回归通过。来源测试 11 项及两个实源检查通过，其中 11 项也包含在全量回归中。红果首集 MP4 返回 HTTP 206，Blender 7 部影片范围读取通过。详见 .toolchain/discovery-analyze.log、discovery-suite.log 和 discovery-live.log。
- Windows 实际联网播放通过。红果八榜进入详情，首集播放走时、暂停、返回详情和榜单成功。Blender 切集、快进和续播通过。详见 .toolchain/discovery-native.log。
- 1280×720 界面检查用当天官网页面快照与预加载图片，日志见 .toolchain/discovery-render3.log。首次直接联网截图受测试计时器影响，单独的真实播放验证使用 Windows CI。官网外部浏览器启动未在实机验证。
- 两个平台 ZIP 与 GitHub SHA-256 一致。核对两份 APK 和 Windows 32 个发行文件，逐项检查各 13 份资源、依赖锁、版本、签名和架构。见 verified.json 及各端 release-manifest.json。
- Android 仅供内测，两个 ABI 使用相同调试证书，与 34b2814 不同，旧版可能无法直接覆盖安装。未测试 Android 和鸿蒙实机，未安装系统组件。Windows 请完整解压到独立目录后运行 xingyu.exe。

## 界面记录

[八榜搜索](rankings.png) · [剧号输入](lookup.png) · [剧目详情](series.png) · [返回筛选结果](filtered.png)

## 文件摘要

| 文件 | SHA-256 |
| --- | --- |
| android-internal/app-arm64-v8a-release.apk | 36ee2630c040401a07b41e442c165f580b6a57eacb127f7e240bbc3086724c2a |
| android-internal/app-armeabi-v7a-release.apk | 2c87ea96ee9d196225ad86065b357a40dc62a497f4baa836b15460843cfbca93 |
| xingyu-7c5f1d9-windows-x64.zip | f6589d19cb107304000f0bc30bf958896a355fd80d2c92704800f1a2ec177804 |
| xingyu-7c5f1d9-android-internal.zip | 5d6c0f6c2217cf245263d454fcebb962dde7acc4095135c05987dc8ee1ce10a8 |
| windows-x64/xingyu.exe | 1efb28056005e6526ee379e8c77b43ff0f00a798a562e2bd38fbf1fb16ac6d45 |
