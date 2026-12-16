# 变更边界
catalog.dart 片库读改写按路径排队并在文件锁内重载，原 schema 不变。main.dart 在初始化、手机状态、错误提示和计时器处接入。playback.dart 保留 generation 并共享释放任务，按剧集跟踪未保存记录。Windows 在构建目录适配锁定插件，不改包缓存。remote_web/index.html 保留轮询协议，细分状态并限制重连。discover、cover、screens 复用现有素材和焦点模型，稳定首页尺寸。test 和 integration_test 复现竞态且隔离用户数据。构建与运行检查保留失败退出。回退按模块撤回源码，片库格式无需迁移。
