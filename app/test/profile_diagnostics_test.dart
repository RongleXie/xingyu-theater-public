import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/app_capabilities.dart';
import '../lib/diagnostics.dart';
import '../lib/profile_store.dart';

void main() {
  test('diagnostics redact secrets and preserve safe URL origin', () {
    final text = redactDiagnostics(
      'GET https://example.test/a?token=abc token=secret password=hunter2',
    );
    expect(text, contains('https://example.test/[已隐藏]'));
    expect(text, isNot(contains('hunter2')));
    expect(text, isNot(contains('token=abc')));
  });

  test('profile store persists current profile selection', () async {
    final directory = await Directory.systemTemp.createTemp('xingyu-profile-');
    addTearDown(() => directory.delete(recursive: true));
    final store = ProfileStore(File(directory.path + '/profiles.json'));
    await store.load();
    await store.add(const UserProfile(id: 'guest', name: '访客', allowDownloads: false));
    await store.switchTo('guest');
    final restored = ProfileStore(File(directory.path + '/profiles.json'));
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.current?.id, 'guest');
    expect(restored.current?.allowDownloads, isFalse);
    store.dispose();
  });

  test('unsupported capability has visible reason', () {
    expect(unsupportedCapabilityMessage(AppCapability.ohos), isNotEmpty);
  });
}
