import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/update_manifest.dart';
import 'package:xingyu/update_store.dart';

void main() {
  test('sha256Hex matches the standard empty and abc vectors', () {
    expect(
      sha256Hex(const []),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      sha256Hex('abc'.codeUnits),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test(
    'install verifies the digest and atomically replaces the target',
    () async {
      final directory = await Directory.systemTemp.createTemp('xingyu-update-');
      addTearDown(() => directory.delete(recursive: true));
      final target = File('${directory.path}/xingyu.apk');
      await target.writeAsString('old', flush: true);
      final bytes = 'new package'.codeUnits;
      final manifest = UpdateManifest(
        version: '1.1.0',
        url: Uri.parse('https://updates.example.test/xingyu.apk'),
        sha256: sha256Hex(bytes),
      );
      await UpdatePackageStore(fetch: (_) async => bytes)
          .install(manifest, target);
      expect(await target.readAsString(), 'new package');
      expect(await File('${target.path}.backup').exists(), isFalse);
    },
  );

  test('bad digest preserves the existing package', () async {
    final directory = await Directory.systemTemp.createTemp('xingyu-update-');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/xingyu.apk');
    await target.writeAsString('old', flush: true);
    final manifest = UpdateManifest(
      version: '1.1.0',
      url: Uri.parse('https://updates.example.test/xingyu.apk'),
      sha256: '0' * 64,
    );
    await expectLater(
      UpdatePackageStore(fetch: (_) async => 'new package'.codeUnits)
          .install(manifest, target),
      throwsA(isA<UpdateIntegrityError>()),
    );
    expect(await target.readAsString(), 'old');
  });

  test('rejects non HTTPS download URLs before fetching', () async {
    var fetched = false;
    final manifest = UpdateManifest(
      version: '1.1.0',
      url: Uri.parse('http://updates.example.test/xingyu.apk'),
      sha256: '0' * 64,
    );
    await expectLater(
      UpdatePackageStore(
        fetch: (_) async {
          fetched = true;
          return const [];
        },
      ).install(manifest, File('unused.apk')),
      throwsA(isA<FormatException>()),
    );
    expect(fetched, isFalse);
  });
}
