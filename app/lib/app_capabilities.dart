import 'dart:io';

enum AppCapability { pip, cast, danmaku, backgroundAudio, ohos }

bool supportsCapability(AppCapability capability) => switch (capability) {
  AppCapability.pip => Platform.isAndroid || Platform.isIOS || Platform.isMacOS,
  AppCapability.cast => Platform.isAndroid || Platform.isIOS,
  AppCapability.danmaku => true,
  AppCapability.backgroundAudio => Platform.isAndroid || Platform.isWindows,
  AppCapability.ohos => false,
};

String unsupportedCapabilityMessage(AppCapability capability) =>
    supportsCapability(capability) ? '' : '当前平台不支持' + capability.name;
