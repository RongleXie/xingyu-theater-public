import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/profile_store.dart';
import 'package:xingyu/proxy_settings.dart';

void main() {
  late Directory directory;
  late File file;
  const guest = UserProfile(id: 'guest', name: '访客', allowDownloads: false);
  const child = UserProfile(id: 'child', name: '儿童', sources: {'blender'});

  ProfileStore window() {
    final store = ProfileStore(file);
    addTearDown(store.dispose);
    return store;
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('xingyu-profiles-');
    file = File.fromUri(directory.uri.resolve('profiles.json'));
    addTearDown(() => directory.delete(recursive: true));
  });

  test(
    'stale windows merge changes while keeping their own active identity',
    () async {
      final first = window(), second = window();
      await Future.wait([first.load(), second.load()]);
      await first.add(guest);
      await second.switchTo(guest.id);
      await first.add(child);
      expect(first.current?.id, 'admin');
      expect(first.canManageUsers, isTrue);
      expect(second.current?.id, guest.id);
      expect(second.canDownload, isFalse);
      await expectLater(second.add(child), throwsStateError);

      final reopened = window();
      await reopened.load();
      expect(reopened.current?.id, guest.id);
      expect(reopened.profiles.map((p) => p.id), ['admin', 'guest', 'child']);
      await second.switchTo(child.id);
      expect(second.canAccessSource('blender'), isTrue);
      expect(second.canAccessSource('hongguo'), isFalse);
    },
  );

  test('overlapping switches, permissions and additions retain all committed profiles', () async {
    final first = window(), second = window();
    await first.load();
    await first.add(guest);
    await second.load();
    await Future.wait([
      first.add(child),
      second.switchTo(guest.id),
      first.update(guest.copyWith(sources: {'hongguo'})),
    ]);
    await expectLater(first.add(child), throwsStateError);
    await expectLater(second.switchTo('missing'), throwsStateError);
    final reopened = window();
    await reopened.load();
    expect(reopened.current?.id, guest.id);
    expect(reopened.canAccessSource('hongguo'), isTrue);
    expect(reopened.profile('child')?.name, child.name);
    expect(await File('${file.path}.tmp').exists(), isFalse);
  });

  test('mutations use the acting window’s latest permissions', () async {
    final first = window(), stale = window();
    await first.load();
    await first.add(guest.copyWith(administrator: true));
    await stale.load();
    await first.switchTo(guest.id);
    await first.update(first.profile('admin')!.copyWith(administrator: false));
    final before = await file.readAsBytes();
    await expectLater(stale.add(child), throwsStateError);
    await expectLater(stale.update(guest), throwsStateError);
    expect(await file.readAsBytes(), before);
    await stale.switchTo('admin');
    expect(stale.canManageUsers, isFalse);
  });

  test(
    'stale edits merge individual fields and freeze permission lists',
    () async {
      final first = window(), other = window();
      await first.load();
      await first.add(guest);
      await other.load();
      final sources = {'blender'};
      final saving = first.update(guest.copyWith(sources: sources));
      sources.add('hongguo');
      await saving;
      await other.update(guest.copyWith(name: '新名称', allowDownloads: true));
      await first.load();
      final updated = first.profile(guest.id)!;
      expect(updated.name, '新名称');
      expect(updated.allowDownloads, isTrue);
      expect(updated.sources, {'blender'});
      expect(updated.sources.clear, throwsUnsupportedError);
      expect(first.profiles.clear, throwsUnsupportedError);
    },
  );

  test(
    'failed initialization, switch, addition and edit publish nothing',
    () async {
      final store = window();
      var notifications = 0;
      store.addListener(() => notifications++);
      final blocker = await Directory('${file.path}.tmp').create();
      await expectLater(store.load(), throwsA(isA<FileSystemException>()));
      expect(store.isLoaded, isFalse);
      expect(store.profiles, isEmpty);
      expect(store.current, isNull);
      expect(notifications, 0);

      await blocker.delete();
      await store.load();
      await store.add(guest);
      expect(notifications, 2);
      final original = await file.readAsBytes();
      await blocker.create();
      for (final operation in [
        () => store.switchTo(guest.id),
        () => store.add(child),
        () => store.update(guest.copyWith(allowDownloads: true)),
      ]) {
        await expectLater(operation(), throwsA(isA<FileSystemException>()));
        expect(await file.readAsBytes(), original);
        expect(store.current?.id, 'admin');
        expect(store.profile(child.id), isNull);
        expect(store.profile(guest.id)?.allowDownloads, isFalse);
        expect(notifications, 2);
      }
      await blocker.delete();
      await store.switchTo(guest.id);
      expect(store.current?.id, guest.id);
      expect(notifications, 3);
    },
  );

  test(
    'malformed or newer profiles cannot be overwritten by an older window',
    () async {
      final store = window();
      await store.load();
      final original = jsonDecode(await file.readAsString()) as Map;
      for (final bad in [
        {...original, 'version': 2},
        {
          ...original,
          'profiles': [guest.toJson(), guest.toJson()],
        },
        {
          ...original,
          'profiles': [store.current!.toJson(), null],
        },
      ]) {
        final contents = jsonEncode(bad);
        await file.writeAsString(contents);
        await expectLater(store.add(child), throwsFormatException);
        expect(await file.readAsString(), contents);
        expect(store.profile(child.id), isNull);
        expect(store.current?.id, 'admin');
      }
    },
  );

  test('migration keeps the local proxy and progress while retiring legacy sessions once', () async {
    final first = window(), second = window();
    await Future.wait([first.load(), second.load()]);
    final legacy = Library(first.legacyLibraryFile);
    addTearDown(legacy.dispose);
    await legacy.savePreferences(
      proxySettings: const ProxySettings(
        mode: ProxyMode.manual,
        host: '127.0.0.1',
        port: 8043,
        username: 'local-user',
        password: 'local-only',
      ),
    );
    final owner = await legacy.beginProgressSession('tide-1');
    await legacy.saveProgressForSession('tide-1', 7, owner.revision);
    final before = await first.legacyLibraryFile.readAsBytes();
    final copied = await Future.wait([
      first.migrateCurrentLibrary(),
      second.migrateCurrentLibrary(),
    ]);
    expect(copied.where((saved) => saved), hasLength(1));
    expect(await first.legacyLibraryFile.readAsBytes(), before);

    final target = Library(first.libraryFileFor('admin'));
    addTearDown(target.dispose);
    await target.load();
    expect(target.progress, {'tide-1': 7});
    expect(target.preferences.proxySettings.password, 'local-only');
    expect(await target.exportJson(), isNot(contains('local-only')));
    expect(
      await target.saveProgressForSession('tide-1', 99, owner.revision),
      isFalse,
    );
    await target.saveProgress('tide-1', 11);
    expect(await first.migrateCurrentLibrary(), isFalse);
    await target.load();
    expect(target.progress, {'tide-1': 11});

    await first.add(guest);
    await first.switchTo(guest.id);
    expect(await first.migrateCurrentLibrary(), isFalse);
    expect(await first.libraryFileFor(guest.id).exists(), isFalse);
  });

  test('Windows process locks serialize separate isolates', () async {
    final store = window();
    await store.load();
    final path = file.path;
    await Future.wait([
      Isolate.run(() async {
        final other = ProfileStore(File(path));
        try {
          await other.load();
          await other.add(guest);
        } finally {
          other.dispose();
        }
      }),
      store.add(child),
    ]);
    await store.load();
    expect(
      store.profiles.map((p) => p.id),
      unorderedEquals(['admin', 'guest', 'child']),
    );
  }, skip: !Platform.isWindows);
}
