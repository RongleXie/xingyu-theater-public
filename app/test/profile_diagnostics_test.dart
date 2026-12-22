import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show SizedBox;

import 'package:xingyu/app_capabilities.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/crash_evidence.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/profile_store.dart';

void main() {
  test('diagnostics redact secrets and preserve safe URL origin', () {
    final text = redactDiagnostics(
      'GET https://example.test/a?token=abc token=secret password=hunter2',
    );
    expect(text, contains('https://example.test/[已隐藏]'));
    expect(text, isNot(contains('hunter2')));
    expect(text, isNot(contains('token=abc')));
    final json = diagnosticsJson({
      'token': 'secret-value',
      'nested': {'password': 'hunter2'},
      'message': 'url https://example.test/a?cookie=private',
    });
    expect(json, isNot(contains('secret-value')));
    expect(json, isNot(contains('hunter2')));
    expect(json, isNot(contains('cookie=private')));
  });

  test('profile store persists current profile selection', () async {
    final directory = await Directory.systemTemp.createTemp('xingyu-profile-');
    addTearDown(() => directory.delete(recursive: true));
    final store = ProfileStore(File('${directory.path}/profiles.json'));
    await store.load();
    await store.add(
      const UserProfile(id: 'guest', name: '访客', allowDownloads: false),
    );
    expect(
      store.libraryFileFor('admin').path,
      isNot(store.libraryFileFor('guest').path),
    );
    expect(
      store.legacyLibraryFile.path,
      isNot(store.libraryFileFor('admin').path),
    );
    expect(store.canAccessSource('hongguo'), isTrue);
    await store.switchTo('guest');
    expect(store.canAccessSource('hongguo'), isFalse);
    await expectLater(
      store.add(const UserProfile(id: 'other', name: '其他')),
      throwsA(isA<StateError>()),
    );
    final restored = ProfileStore(File('${directory.path}/profiles.json'));
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.current?.id, 'guest');
    expect(restored.current?.allowDownloads, isFalse);
    store.dispose();
  });

  test('unsupported capability has visible reason', () {
    expect(unsupportedCapabilityMessage(AppCapability.ohos), isNotEmpty);
  });

  testWidgets('Lounge records redacted profile-scoped crash evidence', (
    t,
  ) async {
    final previousErrorHandler = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = previousErrorHandler);
    final directory = await Directory.systemTemp.createTemp('xingyu-crash-ui-');
    addTearDown(() => directory.delete(recursive: true));
    final library = Library(File('${directory.path}/library.json'));
    await library.load();
    final catalog = Catalog.parse(
      await File('assets/catalog.json').readAsString(),
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(catalog: catalog, library: library, html: ''),
      ),
    );
    await t.pump();

    FlutterError.reportError(
      FlutterErrorDetails(
        exception: StateError('token=private-value'),
        stack: StackTrace.current,
      ),
    );
    final rows = await CrashEvidenceStore(library.crashEvidenceFile!).read();
    expect(rows, hasLength(1));
    expect(rows.single.error, isNot(contains('private-value')));

    await t.pumpWidget(const SizedBox.shrink());
  });
}
