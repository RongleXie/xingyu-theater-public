import 'dart:convert';

import 'package:flutter/services.dart';

enum BuildIdentityKind { local, ci, unknown }

/// Validated, deliberately limited metadata read from the packaged asset.
class BuildIdentity {
  const BuildIdentity._({
    required this.kind,
    required this.appVersion,
    required this.commit,
    required this.run,
    required this.runAttempt,
    required this.flutterVersion,
    required this.frameworkRevision,
    required this.dartVersion,
    required this.pubspecLockSha256,
    required this.sourceTreeSha256,
  });

  const BuildIdentity.unknown()
    : this._(
        kind: BuildIdentityKind.unknown,
        appVersion: null,
        commit: null,
        run: null,
        runAttempt: null,
        flutterVersion: null,
        frameworkRevision: null,
        dartVersion: null,
        pubspecLockSha256: null,
        sourceTreeSha256: null,
      );

  static const assetPath = 'assets/build-info.json';
  static const _keys = {
    'schemaVersion',
    'kind',
    'appVersion',
    'commit',
    'run',
    'runAttempt',
    'flutterVersion',
    'frameworkRevision',
    'dartVersion',
    'pubspecLockSha256',
    'sourceTreeSha256',
  };
  static final _version = RegExp(
    r'^[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?(?:\+[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?$',
  );
  static final _appVersion = RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$');
  static final _sha = RegExp(r'^[0-9a-f]{40}$');
  static final _digest = RegExp(r'^[0-9a-f]{64}$');
  static final _number = RegExp(r'^[1-9][0-9]{0,19}$');

  final BuildIdentityKind kind;
  final String? appVersion;
  final String? commit;
  final String? run;
  final String? runAttempt;
  final String? flutterVersion;
  final String? frameworkRevision;
  final String? dartVersion;
  final String? pubspecLockSha256;
  final String? sourceTreeSha256;
  int get schemaVersion => 1;
  bool get isCi => kind == BuildIdentityKind.ci;

  static Future<BuildIdentity> load({AssetBundle? bundle}) async {
    try {
      // Do not retain an AssetBundle future across widget test async zones.
      return parse(
        await (bundle ?? rootBundle).loadString(assetPath, cache: false),
      );
    } catch (_) {
      return const BuildIdentity.unknown();
    }
  }

  static BuildIdentity parse(String text) {
    try {
      if (text.length > 8192) return const BuildIdentity.unknown();
      final value = jsonDecode(text);
      if (value is! Map<String, dynamic> ||
          value.length != _keys.length ||
          !_keys.every(value.containsKey) ||
          value['schemaVersion'] is! int ||
          value['schemaVersion'] != 1) {
        return const BuildIdentity.unknown();
      }
      bool valid(String key, RegExp pattern) {
        final item = value[key];
        return item is String &&
            item.length <= 128 &&
            pattern.hasMatch(item) &&
            !item.contains('\n');
      }

      if (!valid('appVersion', _appVersion)) {
        return const BuildIdentity.unknown();
      }
      final kind = switch (value['kind']) {
        'ci' => BuildIdentityKind.ci,
        'local' => BuildIdentityKind.local,
        _ => BuildIdentityKind.unknown,
      };
      if (kind == BuildIdentityKind.unknown) {
        return const BuildIdentity.unknown();
      }
      const candidateKeys = {
        'commit',
        'run',
        'runAttempt',
        'flutterVersion',
        'frameworkRevision',
        'dartVersion',
        'pubspecLockSha256',
        'sourceTreeSha256',
      };
      if (kind == BuildIdentityKind.local) {
        if (candidateKeys.any((key) => value[key] != null)) {
          return const BuildIdentity.unknown();
        }
      } else if (!valid('commit', _sha) ||
          !valid('run', _number) ||
          !valid('runAttempt', _number) ||
          !valid('flutterVersion', _version) ||
          !valid('frameworkRevision', _sha) ||
          !valid('dartVersion', _version) ||
          !valid('pubspecLockSha256', _digest) ||
          !valid('sourceTreeSha256', _digest)) {
        return const BuildIdentity.unknown();
      }
      return BuildIdentity._(
        kind: kind,
        appVersion: value['appVersion'] as String,
        commit: value['commit'] as String?,
        run: value['run'] as String?,
        runAttempt: value['runAttempt'] as String?,
        flutterVersion: value['flutterVersion'] as String?,
        frameworkRevision: value['frameworkRevision'] as String?,
        dartVersion: value['dartVersion'] as String?,
        pubspecLockSha256: value['pubspecLockSha256'] as String?,
        sourceTreeSha256: value['sourceTreeSha256'] as String?,
      );
    } catch (_) {
      return const BuildIdentity.unknown();
    }
  }

  bool matchesCandidate({
    required String commit,
    required String run,
    required String runAttempt,
  }) =>
      isCi &&
      this.commit == commit &&
      this.run == run &&
      this.runAttempt == runAttempt;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'kind': kind.name,
    'appVersion': appVersion,
    'commit': commit,
    'run': run,
    'runAttempt': runAttempt,
    'flutterVersion': flutterVersion,
    'frameworkRevision': frameworkRevision,
    'dartVersion': dartVersion,
    'pubspecLockSha256': pubspecLockSha256,
    'sourceTreeSha256': sourceTreeSha256,
  };

  String get diagnosticSummary => switch (kind) {
    BuildIdentityKind.unknown => '构建身份未知',
    BuildIdentityKind.local => '版本 $appVersion · 本地构建',
    BuildIdentityKind.ci => [
      '版本 $appVersion · CI 构建',
      '公开提交 $commit',
      '运行 $run · 重跑 $runAttempt',
      'Flutter $flutterVersion · Dart $dartVersion',
      'Framework $frameworkRevision',
      '依赖锁 $pubspecLockSha256',
      '源码 $sourceTreeSha256',
    ].join('\n'),
  };
}
