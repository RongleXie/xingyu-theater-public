import 'package:flutter/foundation.dart';

enum AppCapability { pip, cast, danmaku, backgroundAudio, ohos }

bool supportsCapability(AppCapability capability) => switch (capability) {
  AppCapability.backgroundAudio =>
    defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows,
  AppCapability.pip ||
  AppCapability.cast ||
  AppCapability.danmaku ||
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
    supportsCapability(capability) ? '' : '当前版本暂不支持${_label(capability)}';

String capabilityLabel(AppCapability capability) => _label(capability);
