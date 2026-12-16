# B · 设计

## 边界与数据流

检查 app/lib/search_panel.dart、screens.dart、episode_grid.dart 和 main.dart 的焦点生命周期。以稳定 ID 恢复列表项，数据变化后回到可用邻项。复用共享 Playback 和既有遥控协议。

## 兼容与回退

沿用现有剧集标识、片库格式和离线入口。按页面回退焦点逻辑，不改片库结构。
