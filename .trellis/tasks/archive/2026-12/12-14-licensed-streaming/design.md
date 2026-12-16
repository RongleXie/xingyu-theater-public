# 设计

官方 PeerTube HTTPS API 的 video-channels/blender_open_movies/videos?count=100 在本机返回 23 条，7 条 licence.id 等于 1。videos/{uuid} 返回文件列表，Spring 和 Caminandes 3 的 MP4 范围读取成功。选择有 Attribution 标记的公开短片，按合集展示真实片名。详情按 UUID 读取，验证频道、授权、来源与文件，失败关闭。在线媒体不打入发行包。对来源显示 Blender Studio / Blender Foundation、原题、来源链接和 CC BY 标注。

- app/lib/catalog.dart 保持离线 JSON 边界，添加 Episode.online、Drama.online、Catalog.mergeOnline。Episode.remoteId 类型 String?，Drama.online 标识使用 isOnline，封面 Uri? posterUrl。Catalog 合并后搜索覆盖剧集名。在线合集使用独立 ID，不修改 Library schema。
- app/lib/online.dart 提供 abstract interface class OnlineSource，Future<List<Drama>> load()、Future<Uri> resolve(Episode episode)。BlenderSource() 实现。按需加载目录，播放时再次请求详情。已检出同源文件 URL 位于 /object-storage/web_videos/，文件名与作品 UUID 不必相同。
- main.dart、discover.dart、screens.dart、cover.dart、lounge_remote.dart 连接视图、搜索与遥控，显式联网，展示授权、失败和重试。通过 Playback(library,catalog,source: source) 在初始化控制器前 resolve，Playback.updateCatalog(Catalog catalog) 支持动态目录和 next。一个播放器，原有生命周期、释放与进度保护保留。网络媒体使用 VideoPlayerController.networkUrl。
- app/test、integration_test、工作流、README 覆盖异常和正常流程。保持现有平台构建与旧验收标准，外部服务实时测试独立触发。未更改手机协议，遥控仅发送 ID 和元数据。
