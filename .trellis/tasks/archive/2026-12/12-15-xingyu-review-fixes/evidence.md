# 八项修复的验证记录

原始版本 143b67a6026ea57fc64ea26ebf47dcde696afdbc。用户已确认三个子任务的全部目标。私有仓库 RongleXie/xingyu-theater，分支 main。

## 工作区验证

- 本地 Node 直接执行 app/tool/check_remote_search.mjs。原网页漏搜 ttfys、yqsg，修复后内置 8 部剧的标题和首字母全部命中。题材、分集、英文空格、无结果和清空均通过。
- git diff --check 通过。Trellis 四份任务各有两份上下文清单，每份 4 条，均通过 task.py validate。
- 本机无可用 Flutter、Dart 命令。仅使用现有环境。CI 结果及新包摘要单独记录，原版本的通过记录不能替代本轮验证。
- 独立复核指出控制器提前更新倍速缓存、暂停时延迟提交的行为。新解码器以 1 倍起播，恢复失败回写确认值。调速期间暂停再播放时，确认或回退后恢复，再次暂停和切集取消恢复。新增 4 个交错用例。插件始终不回答时仍提示超时，需切集或退出。修订后复核未发现其他阻断。

## 回归索引

| 项 | 对应检查 |
| --- | --- |
| 1 | catalog_test 和 playback_test 覆盖排队等待期间取消、临时文件替换前取消、返回、切集、有效接管及旧窗口继续保存。 |
| 2 | playback_test 覆盖阻塞 16 秒、暂停与跳转、最终回退位置、松手一次跳转及重试。 |
| 3 | 实际网页的 Node 回归。 |
| 4 | online_widget_test 重现首次加载期间手机选择离线剧，验证两次返回和缓存保护。 |
| 5 | catalog_test 从两窗口交错修改后重开，验证独立字段和冲突字段。 |
| 6 | bootstrap_test 验证原字节、备份提示和再次启动。 |
| 7 | playback_test 验证恢复失败、超时、未切集与已切集的迟到回调。 |
| 8 | preview_probe_test 区分上游、原生失败及进度错配，stream_test 验证暂停 1.5 秒、返回、同一集和秒数。 |

## 最终验收

2026-12-15，私有 main 按三批提交 bbd63be、74870f6、f25ccdb，最后一次推送包含全部 20 个文件。分组确认回复在推送后到达，与实际分组一致。未提交本地管理和分析资料。原审查报告保留在 [143b67a 审查](../../../12-15-xingyu-version-review/review.md)。

[Actions 49533202642](https://github.com/RongleXie/xingyu-theater/actions/runs/49533202642) 第 1 次运行成功。完整提交为 f25ccdb0ea6b8e2460c0d4908d65407ae4aa5cd9。未重跑，无需同范围追加提交。

| 环境 | 结果 |
| --- | --- |
| Ubuntu 24.04，作业 152502625895 | 锁定 Flutter 和依赖、Dart 格式、静态分析通过。离线测试 128 通过，2 项 Windows 专有文件锁测试跳过。包含首页多尺寸、观看路径和 8 项回归。实际网页 Node 回归通过，Android 两种 ABI 打包成功。 |
| Windows 2022，作业 152502625355 | 片库和启动测试 30 项均通过，覆盖 Linux 跳过的运行时锁冲突与跨隔离区串行读写。x64 发行包、原生播放集成和三个联网步骤均通过。空库和旧库跨进程从 11 秒推进至 16 秒。 |
| 本机 Windows x64 | 使用下载并校验的包执行 python -B .toolchain/next_matrix.py f25ccdb w0 w1 recovery。1264×681，7 次启动和退出均成功。空库和旧库在 10 秒检查点之后关窗保存至 11 秒，重启推进到 16 秒，退出保存 17 秒。锁占用时旧库字节保持不变，解锁后关窗保存 11 秒，再次启动后保存 18 秒。旧收藏、历史、追剧、预约和其他剧集进度均保留。只使用隔离目录。 |

## 联网样本

- Blender 的目录、MP4 范围读取及两部原生播放通过。Caminandes 3 保存 6 秒，重新挂载后首读 5 秒并继续推进。
- 红果 8 榜各 20 项，合并去重 109 部。媒体范围检查时《与君朝朝赴明月》详情读取失败，记录失败阶段后《闪婚老公动了心》首集返回 HTTP 206，读取字节 0 至 4095。
- 独立原生播放检查中《与君朝朝赴明月》首集 hg-7714345386122431512-1 播放至 1 秒，暂停后 1.5 秒内时钟稳定。返回原详情、合并榜单并重读片库，同集进度为 1 秒。没有跳过原生播放错误。不能据此保证上游始终可用。

## 本地交付

交付目录为 dist/f25ccdb，保留 dist/143b67a。通过 next_download.py 和 verify_delivery.py 校验服务端 ZIP 摘要、运行号、提交、清单、依赖锁及两端各 13 项资源。Windows 文件 32/32，PE x64 检查通过。Android 文件 2/2，包名 studio.xingyu.xingyu，版本 1.0.0，最低 API 24，目标 API 36，ARM32 与 ARM64 版本码各为 1001 和 2001，ABI 与单一测试证书一致。详见 [verified.json](../../../../../dist/f25ccdb/verified.json)。

| 文件 | SHA-256 |
| --- | --- |
| windows-x64-16876461556.zip | abff3494ac193efe869d6582eaf81f95c8b6e6e8fbc16d13e96206ccb5a89ba0 |
| android-internal-16876777723.zip | dfd3c3dfbee117a6f8611d2987cab52a697ee34ebd552c5391c9214f970a1aec |
| xingyu.exe | ead54d722070c7a332cddf7b53505af325ee70e49d27ede00e20f425645314cb |
| app-armeabi-v7a-release.apk | ddb00f22767705221e932421fd4549f9a1408593ff1b127e6fdf43d1c9d893cb |
| app-arm64-v8a-release.apk | 110491aeb2ed3619f9a79c489871430867fcdfae62258af6e722a05d2894c3b0 |

本轮 8 项均达到所定验收条件。未安装系统组件，未对真实个人片库操作。未做 Android 实机、实体手机联调、正式签名或公开发布。系统临时目录错误 5 的环境根因不在本轮 8 项范围内。
