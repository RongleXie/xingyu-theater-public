import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/update_manifest.dart';

void main() {
  test('update manifest requires HTTPS and compares versions', () {
    final manifest = UpdateManifest.fromJson(
      '{"version":"1.2.0","url":"https://example.test/xingyu.apk","notes":["修复"]}',
    );
    expect(manifest.version, '1.2.0');
    expect(compareVersions('1.2.0', '1.1.9'), greaterThan(0));
    expect(compareVersions('1.2.0+2', '1.2.0+1'), 0);
    expect(
      () => UpdateManifest.fromJson(
        '{"version":"1.2.0","url":"http://example.test/xingyu.apk"}',
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
