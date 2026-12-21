enum AppCapability { pip, cast, danmaku, backgroundAudio, ohos }

bool supportsCapability(AppCapability capability) => switch (capability) {
  AppCapability.pip ||
  AppCapability.cast ||
  AppCapability.danmaku ||
  AppCapability.backgroundAudio ||
  AppCapability.ohos => false,
};

String _label(AppCapability capability) => switch (capability) {
  AppCapability.pip => '画中画',
  AppCapability.cast => '投屏',
  AppCapability.danmaku => '弹幕',
  AppCapability.backgroundAudio => '后台播放',
  AppCapability.ohos => '鸿蒙原生播放',
};

String unsupportedCapabilityMessage(AppCapability capability) =>
    supportsCapability(capability) ? '' : '当前版本暂不支持' + _label(capability);
