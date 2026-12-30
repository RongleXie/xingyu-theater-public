import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/build_identity.dart';

class _IdentityBundle extends CachingAssetBundle {
  _IdentityBundle(this.content);
  final String? content;
  @override
  Future<ByteData> load(String key) async {
    expect(key, BuildIdentity.assetPath);
    if (content == null) throw StateError('missing');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(content!)));
  }
}

Map<String, Object?> _ci() => {
  'schemaVersion': 1,
  'kind': 'ci',
  'appVersion': '1.0.0+1',
  'commit': 'a' * 40,
  'run': '52578468012',
  'runAttempt': '2',
  'flutterVersion': '3.50.3',
  'frameworkRevision': 'b' * 40,
  'dartVersion': '3.13.0',
  'pubspecLockSha256': 'c' * 64,
  'sourceTreeSha256': 'd' * 64,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CI identity round trips only validated fields and binds attempts', () {
    final value = _ci();
    final identity = BuildIdentity.parse(jsonEncode(value));
    expect(identity.kind, BuildIdentityKind.ci);
    expect(identity.toJson(), value);
    expect(identity.diagnosticSummary, contains('版本 1.0.0+1'));
    expect(
      identity.matchesCandidate(
        commit: 'a' * 40,
        run: '52578468012',
        runAttempt: '2',
      ),
      isTrue,
    );
    for (final field in ['commit', 'run', 'runAttempt']) {
      final expected = {
        'commit': 'a' * 40,
        'run': '52578468012',
        'runAttempt': '2',
      }..[field] = field == 'commit' ? 'e' * 40 : '9';
      expect(
        identity.matchesCandidate(
          commit: expected['commit']!,
          run: expected['run']!,
          runAttempt: expected['runAttempt']!,
        ),
        isFalse,
      );
    }
  });

  test('local identity cannot carry CI claims', () {
    final local = _ci()..['kind'] = 'local';
    for (final key in local.keys.toList()) {
      if (!['schemaVersion', 'kind', 'appVersion'].contains(key)) {
        local[key] = null;
      }
    }
    final identity = BuildIdentity.parse(jsonEncode(local));
    expect(identity.kind, BuildIdentityKind.local);
    expect(identity.diagnosticSummary, contains('本地构建'));
    expect(identity.isCi, isFalse);
    local['commit'] = 'a' * 40;
    expect(
      BuildIdentity.parse(jsonEncode(local)).kind,
      BuildIdentityKind.unknown,
    );
  });

  test('invalid identities discard the full payload', () {
    final candidates = <Object?>[
      null,
      [],
      {},
      {'schemaVersion': 1},
    ];
    for (final key in _ci().keys) {
      candidates.add(_ci()..remove(key));
    }
    for (final entry in {
      'schemaVersion': 1.0,
      'kind': 'release',
      'appVersion': 'title',
      'commit': 'abc123',
      'run': '0',
      'runAttempt': 1,
      'flutterVersion': 'https://private.example',
      'frameworkRevision': 'C:/private/file',
      'dartVersion': 'Authorization secret',
      'pubspecLockSha256': 'title-and-series-100',
      'sourceTreeSha256': 'password=secret',
    }.entries) {
      candidates.add(_ci()..[entry.key] = entry.value);
    }
    candidates.add(_ci()..['url'] = 'https://private.example/path');
    for (final candidate in candidates) {
      final identity = BuildIdentity.parse(jsonEncode(candidate));
      expect(identity.kind, BuildIdentityKind.unknown);
      expect(identity.toJson().values.whereType<String>(), ['unknown']);
      expect(identity.diagnosticSummary, '构建身份未知');
    }
    expect(BuildIdentity.parse('{').kind, BuildIdentityKind.unknown);
    expect(BuildIdentity.parse('x' * 8193).kind, BuildIdentityKind.unknown);
  });

  test(
    'the asset loader uses the same decoder and tolerates missing bytes',
    () async {
      final identity = await BuildIdentity.load(
        bundle: _IdentityBundle(jsonEncode(_ci())),
      );
      expect(identity.toJson(), _ci());
      for (final content in <String?>[null, '{', '{}']) {
        final unknown = await BuildIdentity.load(
          bundle: _IdentityBundle(content),
        );
        expect(unknown.kind, BuildIdentityKind.unknown);
      }
    },
  );
}
