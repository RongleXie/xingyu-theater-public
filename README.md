# 星屿剧场

Flutter 短剧客户端，Android TV 使用 Media3，Windows x64 使用 Media Foundation。首次打开默认在发现页展示红果综合热播榜。启动只请求这一份榜单和可见封面，点击剧目后才读取详情，不自动播放。

## 使用

有缓存时先展示上次成功加载的榜单，随后刷新。没有缓存且请求失败时，首页显示本地剧目和重试入口。选择「本地片库」会记住偏好，下次启动直接使用本地内容。选择「切回红果」恢复在线推荐。Windows 可用 `xingyu.exe --local` 仅本次以本地模式启动。

焦点位于推荐区时按 Page Up 或 Page Down 切换推荐，也可左右滑动或点击圆点。顶部四个图标依次为分类、我的、搜索和设置。本地片库含 8 部原创演示剧目、4 个榜单和 24 条选集记录，轮用 3 段 24 秒的原创配乐风景视频。新剧日历中的预告时间仅供演示。摄影来源见 [封面清单](app/PHOTOS.md)。


- 方向键移动焦点，Enter 确认，Esc 或系统返回键逐层退出。红果剧目先进入详情，本地剧目也可直接播放。追剧、收藏、预约和观看进度写入设备应用支持目录的 library.json。预约仅保存标记。
- 追剧页进入时按需检查红果官网明确列出的分集，封面显示新增集数，并提供手动刷新和失败重试。首次成功检查建立基线，打开已核实的详情后清除已读提示。暂时无法刷新时保留上次结果。
- 选集后可暂停、前后跳转 5 秒、拖动进度和切换下一集。片源异常时可重试。播放过程中每隔约 5 秒保存进度，暂停、切集和退出时再次保存。
- Windows 正常关窗时最多等待 5 秒完成保存。强制结束进程或存储故障时，最后一次进度可能丢失。片库锁被占用时每次尝试最多重试约 2 秒。
- 如果播放时出现“该集进度仅在本窗口有效”，同一窗口重开该集仍可续播。临时进度不会回写或覆盖其他窗口记录，详情页仍显示原片库的进度。若启动时就提示“本次更改仅在本窗口有效”，收藏和历史等更改也会在关窗时丢失。请在存储恢复后重启应用。
- 手机和客户端连入同一可信局域网。在客户端选择「手机遥控」和局域网 IPv4 地址，用手机浏览器扫描二维码。配对码两分钟有效，单手机会话默认两小时，可在任一端断开。使用未加密的本地 HTTP，未开启时不监听。请勿将二维码转发给他人或开放公网端口。

## 在线内容

- 新剧推荐加载新剧榜。排行榜可切换综合、真人、漫剧、AI 剧热播榜及新剧、热搜、必看、收藏榜。搜索时按需补齐八个公开榜单，按剧名匹配，同一剧号只显示一次。搜索范围限这些榜单，部分加载失败时可以重试失败项。本地结果单独显示，支持中文、题材、拼音及首字母。
- 想找榜外剧目时，选择「剧号 / 链接」，输入数字剧号或形如 `https://hongguoduanju.com/detail?series_id=7714345386122431512` 的红果官网详情链接。返回后保留之前的搜索结果。
- 详情页区分全剧集数与官网实际列出的分集。确认官网提供公开首集后才显示「首集试看」。首次点击可复用该集已校验的播放地址，失败后重试会重新解析，时长由官网决定。其他分集可通过系统浏览器打开，未安装浏览器时可复制链接。即使官网未列出分集，也可从已核实的剧目详情前往官网。未接入私有模块、账号或全剧播放授权。
- 「在线片库」按需加载 Blender Open Movies 官方频道的公开 CC BY 短片。作品署名 Blender Studio / Blender Foundation，详见每个合集的「来源与许可」。支持片名、合集名和拼音搜索，片库加载后可在手机遥控中选集。每次播放重新检查频道和许可，选择最高 720p 的可用 MP4。
- 红果榜单摘要、更新时间和已记住的剧目资料单独存放在片库旁的 `library.json.hongguo.json`。缓存不含视频和播放地址。手机遥控可控制当前红果首集的播放、暂停和重试。
- 支持下载的剧目可在详情页选择「下载本集」。在「设置」的「下载任务」中暂停、续传或播放已完成的文件。离线播放沿用原剧集的观看进度，文件缺失时请删除任务后重新下载。离线播放不会自动联网切集。
- 从「设置」进入「用户资料」可切换当前窗口使用的片库、下载目录、网络代理和推荐缓存。切换时旧下载暂停，手机遥控断开。下载和播放已下载文件都需要当前用户拥有下载权限和对应来源权限。

在 app 目录运行以下联网检查。前两项验证实时目录、剧集信息和媒体文件头。最后一项在 Windows 用原生播放器验证自然走时、暂停、切集、续播和红果首集试看。手动运行 Build theater 时勾选 live 或在推送提交信息中包含 [live] 可触发 Windows 联网测试。

~~~sh
flutter test --no-pub tool/live_hongguo_test.dart
flutter test --no-pub tool/live_source_test.dart
flutter test --no-pub -d windows integration_test/stream_test.dart
~~~

## 构建与验证

使用 Flutter 3.50.3，revision 493b58a7f990b9f69491a0116208c713946ece77，Dart 3.14.3。检出后进入 app 目录。以下命令使用工程锁文件。

~~~sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
~~~

### Android ARM32 和 ARM64

JDK 17、Android SDK 36、NDK 28.2.13676358、Gradle wrapper 9.5.0。应用 ID 为 studio.xingyu.xingyu，版本 1.0.0+1，最低 API 24。没有签名环境变量时构建使用调试证书，仅限内部测试。正式分发时可在手动 CI 中勾选 release_signing，由 GitHub Secrets 注入 XINGYU_KEYSTORE_BASE64、XINGYU_KEYSTORE_PASSWORD、XINGYU_KEY_ALIAS、XINGYU_KEY_PASSWORD 和 XINGYU_EXPECTED_CERT_SHA256。密钥及密码留在仓库之外。

~~~sh
flutter build apk --release --target-platform android-arm,android-arm64 --split-per-abi
bash tool/check_apks.sh
~~~

验证脚本在 Linux 运行，需要 ANDROID_HOME、aapt、apksigner 和 unzip。产物在 build/app/outputs/flutter-apk，按设备 ABI 选择 armeabi-v7a 或 arm64-v8a。verification.txt 记录实际版本、SDK、架构、签名及散列。

### Windows x64

需要带 C++ 桌面开发工作负载的 Visual Studio 2022、Windows SDK 和 CMake。目标机需要可用的 Media Foundation 和对应的 Visual C++ x64 运行库。使用 PowerShell 构建，分发时保留整个 Release 目录。

~~~powershell
flutter build windows --release
./tool/check_windows.ps1
./build/windows/x64/runner/Release/xingyu.exe
~~~

### CI 和设备检查

GitHub Actions 的 Build theater 工作流可手动触发，main 分支的 app 或工作流变更也会触发。两个任务分别上传 android-internal 和 windows-x64。Windows 上传构建结果后，分别用空片库和旧版片库启动发布包。每组验证两次自动保存、正常关窗保存及同目录重启续播，再运行插件集成测试。请分别核对构建步骤和播放测试结果。

使用 flutter devices 确认设备，再运行以下命令。集成测试使用独立临时片库，验证自然走时、暂停、快进、切集和重新加载后的续播。Windows 的 Debug 集成测试会模拟不提供显示输出，验证定时刷新。

~~~sh
flutter test -d DEVICE_ID integration_test/playback_test.dart
~~~

分别在 API 24 ARM32、ARM64 TV、Windows x64 检查离线启动、导航、播放画面和音频、暂停、跳转、切集、重启续播与错误恢复。使用实体手机检查配对、搜索、控制、撤销和切网。记录机器型号、系统、ABI、包哈希及结果。模拟回调或产物校验无法证明设备兼容性。

### 素材与代码入口

app/lib/main.dart 管理页面和共享播放器，bootstrap.dart 加载资源和片库，lounge_remote.dart 负责遥控状态和命令，search_panel.dart 实现搜索，episode_grid.dart 按需构建选集，screens.dart 实现详情和播放界面，catalog.dart 处理片库和本地数据，playback.dart 接入原生播放器，remote.dart 与 remote_web/index.html 提供局域网控制。素材已包含在工程内。需要重新生成时，准备 Python、Pillow、NumPy、FFmpeg 及可用中文字体，将 XINGYU_FONT 指向字体文件，再执行 python tool/generate_media.py。


### 多窗口与选集

个人片库首次写入时升级到版本 2。升级前退出旧版窗口并备份 library.json。旧版 22588aa 会拒绝打开新版片库。多个窗口播放同一集时，最后打开的窗口负责保存进度，其他窗口重新打开该集即可接手续播。方向键移动选集，Home 和 End 定位首尾。手机遥控页面按展开的剧目加载选集。

Windows 默认片库位于 `%APPDATA%\studio.xingyu\星屿剧场\library.json`。启动时如无法创建目录、打开锁文件、取得写锁或读取片库，应用会尽量读取已有记录，并在首页提示本次更改仅在当前窗口有效。更高版本的片库原样保留，需升级应用才能读取。临时模式下仍可播放和续播，关闭窗口后本次改动会丢失。恢复目录读写权限或关闭占用文件的程序后，重新启动应用即可再次加载磁盘片库。

### 内测产物验收

每个 CI 包的 release-manifest.json 记录源码提交、运行编号、依赖锁与文件 SHA-256。下载后核对提交和清单，Android 同一轮两个 APK 还须通过签名验证、证书一致性和版本码检查。Windows 应保留完整发布目录。构建会将打包后的离线目录、海报、媒体和网页与源码逐项比对。

工程提供 Android 和 Windows 客户端，没有 HarmonyOS 原生工程或 HAP。使用鸿蒙手机的浏览器遥控与在鸿蒙设备上安装播放器是两项独立验收。前者需记录浏览器版本、设备型号、系统版本、同网拓扑、电视版本及配对、控制、重连和断开结果。后者先确认设备运行时和支持的包格式。没有这些实测记录时兼容性保持待验。

本地内容使用随包演示片段。接入正式目录前应确认每项内容的播放授权、可用区域与期限、封面和字幕使用权，再用独立适配器映射稳定剧集 ID。接入验收覆盖授权到期、下架、断网、清晰度切换和续播。正式签名及分发另行管理。
