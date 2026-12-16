# E · 双平台内测交付

2026-12-15，私有仓库 RongleXie/xingyu-theater，main 提交 143b67a6026ea57fc64ea26ebf47dcde696afdbc。[运行 49494638595](https://github.com/RongleXie/xingyu-theater/actions/runs/49494638595) 第 1 次通过。Windows 作业 152369474307，Ubuntu 作业 152369474805。

## E1 产物与回归

工作区 dist/143b67a。按本次运行产物 ID 下载，压缩包与服务端摘要一致。两个 release-manifest.json 的提交、运行及文件摘要逐项通过。依赖锁按换行格式验证。两端均复核 13 项目录、网页、海报与媒体。结果保存在 verified.json。

| 产物 | ID 或平台 | SHA-256 |
| --- | --- | --- |
| windows-x64 | 16856987897 | a7d6adcb047d8bed2c87bb4105f5556d0fd0c989f03eea4d31f651bcc943eed1 |
| android-internal | 16857623587 | 3f8f8022d68e6d82258b0bb0913e6927d5fef2037521ca6448c3a098554e1b90 |
| xingyu.exe | x64 | c15788acb84e5bc0b341678ca430bf74e85e813e53404dc2fbd50dac8cc2afc2 |
| app-armeabi-v7a-release.apk | ARM32 | bf86f8fefd457b29bda2baf02d14b790faef45b2a617a4d513164e6e02bcf35c |
| app-arm64-v8a-release.apk | ARM64 | 0b0244cdb83998ba2ebf75bd7ee1dc2b70d9354b066594f54f1dd13e3d19bf58 |

Windows 32 个文件通过校验，主程序及 Flutter、视频插件均为 x64。Windows 2022 的原生播放通过，空库和旧库均由 10 秒关窗保存至 11 秒，重启到 16 秒。详见 [D](../12-15-win-storage-matrix/evidence.md)。

Android 的 check_apks.sh 与本地复核通过。包名 studio.xingyu.xingyu，1.0.0，版本码 1001 和 2001，最低 SDK 24，目标 36。两个包均为 Android Debug 单一测试签名，证书 SHA-256 为 2d458c7cf079b2b84eb21e35afac0eb6907786d048dbb9f0691722803fa261ff。Android 实机待测。

Ubuntu 完成 Dart 格式、Flutter 分析和离线测试，105 项通过。跳过的 2 个 Windows 锁用例均在 Windows 的 26 项回归中通过。

## E2 联网结果与历次运行

| 运行 | 结果 |
| --- | --- |
| 49488399028 第 1 次 | 首页三个尺寸的向下焦点断言只接受详情，实际也能到播放。另有格式差异、榜首详情解析失败和原生试看未走时。Android 构建未执行。 |
| 49489566582 第 1 次 | 修正焦点断言与格式后离线和打包通过。首集 HTTP 206，原生页面显示剧集加载失败，等待 hgPreview 超时。 |
| 49494638595 第 1 次 | 两端构建通过。Blender 两部真实媒体走时、暂停、切换和 6 秒重挂续播通过。红果 110 部，第三个候选首集 206，原生第二个候选重试后走时并保存。 |

候选按来源逐次记录失败，详见 [C](../12-15-source-playback/evidence.md)。红果上游内容存在可用性波动。
