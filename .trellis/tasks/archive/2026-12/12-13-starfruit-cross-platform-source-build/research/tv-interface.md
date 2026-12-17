# TV 界面取证与实现对照

2026-12-13。只读本地 Android 0.43.111 ARM32、ARM64 和 Windows 0.29.63 包，不启动样本。两份 APK 的文件清单均没有 Dart 源文件。对 Android 的 libapp.so 和 Windows 分发包的载荷区检索 UTF-16LE 的有限界面词表与可见的 Dart 文件路径。可见的路径和标签能够确认页面存在，无法从中得出所有参数、函数体或实际操作顺序。

|区域|静态线索|参照与实现|
|---|---|---|
|导航|三包均有发现、追剧、最近观看、新剧日历、新剧推荐、排行榜|以用户提供的 1264×681 截图确定顺序和边界。手机页使用另一套导航。|
|首页|home_page.dart、home_rows.dart、poster_card.dart、liquid_glass.dart|居中 558×50 胶囊、左侧遥控、右侧四个工具按钮，横幅 1143×246，六张 160×213 竖卡。|
|详情播放|detail_page.dart、player_page.dart、加入追剧、收藏、预约、选集|独立保存状态，沿用自有三段视频。其他页面无对应参照图，无法认定原版几何。|
|工具|category_page.dart、account_page.dart、search_page.dart、settings_home.dart|按图标和模块推断入口，做离线功能。没有线上登录或真实播出日期。|
|字体|两份 Android 包都有 NotoSansSC 400 / 500 / 600 / 700|使用操作系统回退字体，海报为独立摄影配图和 Flutter 文字。|

研究文件 layers.manifest.json 记录截图及 750 基准尺寸。dist/visual/compare.html 使用本机截图与 Flutter 渲染进行滑块对比，不上传。参考截图未说明具体客户端版本。没有从截图裁出商业海报用于发布。
