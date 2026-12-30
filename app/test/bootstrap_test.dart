import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/build_identity.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/profile_store.dart';

class _BuildIdentityBundle extends CachingAssetBundle {
  _BuildIdentityBundle(this.content);
  final String? content;

  @override
  Future<ByteData> load(String key) async {
    if (content == null) throw StateError('missing');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(content!)));
  }
}

void main() {
  late Directory profile;
  late File file;

  setUp(() {
    profile = Directory.systemTemp.createTempSync('xingyu-startup-');
    file = File.fromUri(profile.uri.resolve('studio.xingyu/星屿剧场/library.json'));
  });
  tearDown(() async {
    for (var attempt = 0; ; attempt++) {
      try {
        if (await profile.exists()) await profile.delete(recursive: true);
        return;
      } on FileSystemException catch (error) {
        if (error.osError?.errorCode != 32) rethrow;
        if (attempt >= 240) return;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
  });

  Future<Lounge> waitForLounge(WidgetTester tester) async {
    // Alternate real disk completions with widget frames on the fake clock.
    for (var i = 0; i < 200 && find.byType(Lounge).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(Lounge), findsOneWidget);
    expect(find.text('热门剧'), findsOneWidget);
    return tester.widget<Lounge>(find.byType(Lounge));
  }

  Future<Lounge> mount(WidgetTester tester, Theater theater) async {
    // Do not reuse asset futures from another test's fake async zone.
    rootBundle.evict('assets/catalog.json');
    rootBundle.evict('remote_web/index.html');
    await tester.pumpWidget(theater);
    return waitForLounge(tester);
  }

  Future<Library> launch(WidgetTester tester) async {
    final lounge = await mount(
      tester,
      Theater(libraryFile: file, localOnly: true),
    );
    return lounge.library;
  }

  for (final content in <String?>[null, '{', '{}']) {
    testWidgets('unknown build identity keeps startup usable ($content)', (
      tester,
    ) async {
      final lounge = await mount(
        tester,
        Theater(
          libraryFile: file,
          localOnly: true,
          buildIdentityBundle: _BuildIdentityBundle(content),
        ),
      );
      expect(lounge.buildIdentity.kind, BuildIdentityKind.unknown);
      expect(lounge.library.favorites, isEmpty);
      expect(find.textContaining('点击重试'), findsNothing);
    });
  }

  testWidgets('creates the profile directory and loads a fresh library', (
    tester,
  ) async {
    final library = await launch(tester);
    expect(tester.widget<Lounge>(find.byType(Lounge)).onProfileChanged, isNull);
    expect(find.textContaining('仅在本窗口有效'), findsNothing);
    expect(find.textContaining('已备份'), findsNothing);
    expect(library.favorites, isEmpty);
    expect(file.parent.existsSync(), isTrue);
    expect(file.existsSync(), isFalse);
  });

  testWidgets('a profile list cannot enable switching a fixed library', (
    tester,
  ) async {
    final profilesFile = File.fromUri(profile.uri.resolve('profiles.json'));
    final store = ProfileStore(profilesFile);
    await tester.runAsync(store.load);
    store.dispose();
    final lounge = await mount(
      tester,
      Theater(libraryFile: file, profilesFile: profilesFile, localOnly: true),
    );
    expect(lounge.profileStore!.current!.id, 'admin');
    expect(lounge.onProfileChanged, isNull);
  });

  testWidgets('switching remounts the active library and survives restart', (
    tester,
  ) async {
    final profilesFile = File.fromUri(profile.uri.resolve('profiles.json'));
    final theater = Theater(profilesFile: profilesFile, localOnly: true);
    final first = await mount(tester, theater);
    final profiles = first.profileStore!;
    final adminFile = profiles.libraryFileFor('admin');
    await tester.runAsync(() async {
      await first.library.setFavorite('roof', true);
      await profiles.add(const UserProfile(id: 'guest', name: 'Guest'));
      await profiles.switchTo('guest');
    });
    final original = adminFile.readAsBytesSync();
    first.onProfileChanged!();
    await tester.pump();
    final guest = await waitForLounge(tester);
    expect(guest.key, isNot(first.key));
    expect(guest.profileStore!.current!.id, 'guest');
    expect(guest.library.favorites, isEmpty);
    await tester.runAsync(() => guest.library.setFavorite('tide', true));
    await tester.pumpWidget(const SizedBox.shrink());

    final reopened = await mount(tester, theater);
    expect(reopened.profileStore!.current!.id, 'guest');
    expect(reopened.library.favorites, {'tide'});
    expect(adminFile.readAsBytesSync(), original);
  });

  testWidgets('local-only restart keeps the migrated profile library', (
    tester,
  ) async {
    final profilesFile = File.fromUri(profile.uri.resolve('profiles.json'));
    final legacyFile = File.fromUri(profile.uri.resolve('library.json'));
    legacyFile.parent.createSync(recursive: true);
    legacyFile.writeAsStringSync(
      '{"version":1,"favorites":["roof"],"following":[],"reserved":[],"history":[],"progress":{"tide-1":7}}',
    );

    Future<Library> launchProfile() async {
      final lounge = await mount(
        tester,
        Theater(profilesFile: profilesFile, localOnly: true),
      );
      return lounge.library;
    }

    final migrated = await launchProfile();
    expect(migrated.progress['tide-1'], 7);
    await tester.runAsync(() => migrated.saveProgress('lantern-1', 4));
    await tester.pumpWidget(const SizedBox.shrink());

    final reopened = await launchProfile();
    expect(reopened.progress['tide-1'], 7);
    expect(reopened.progress['lantern-1'], 4);
    expect(legacyFile.readAsStringSync(), contains('"tide-1":7'));
  });

  testWidgets('damaged library shows its backup name', (tester) async {
    file.parent.createSync(recursive: true);
    const original = [0xff, 0xfe, 0, 42];
    file.writeAsBytesSync(original);
    final library = await launch(tester);
    final backup = file.parent
        .listSync()
        .where((item) => item.path.startsWith('${file.path}.invalid-'))
        .single;
    expect(File(backup.path).readAsBytesSync(), original);
    expect(find.textContaining('原文件已备份'), findsOneWidget);
    expect(find.textContaining(backup.uri.pathSegments.last), findsOneWidget);
    expect(find.textContaining(profile.path), findsNothing);
    expect(find.textContaining('仅在本窗口有效'), findsNothing);
    await tester.runAsync(() => library.setFavorite('roof', true));
    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = await launch(tester);
    expect(reopened.favorites, {'roof'});
    expect(find.textContaining('已备份'), findsNothing);
    expect(File(backup.path).readAsBytesSync(), original);
  });

  testWidgets('a blocked lock still allows temporary playback and resume', (
    tester,
  ) async {
    file.parent.createSync(recursive: true);
    const original =
        '{"version":1,"favorites":["roof"],"reserved":[],"progress":{}}';
    file.writeAsStringSync(original);
    final blocker = Directory('${file.path}.lock')..createSync();
    final library = await launch(tester);
    expect(find.textContaining('仅在本窗口有效'), findsOneWidget);
    expect(find.textContaining('打开片库锁文件失败'), findsOneWidget);
    expect(find.textContaining(profile.path), findsNothing);
    expect(library.favorites, {'roof'});
    blocker.deleteSync();
    await library.setFavorite('tide', true);
    final first = await library.beginProgressSession('lantern-1');
    expect(
      await library.saveProgressForSession('lantern-1', 6, first.revision),
      isTrue,
    );
    final second = await library.beginProgressSession('lantern-1');
    expect(second.seconds, 6);
    expect(
      await library.saveProgressForSession('lantern-1', 9, first.revision),
      isFalse,
    );
    expect(library.favorites, {'roof', 'tide'});
    expect(library.progress['lantern-1'], 6);
    expect(file.readAsStringSync(), original);
    expect(file.parent.listSync(), hasLength(1));
  });

  testWidgets('restart restores disk saves after a blocked lock', (
    tester,
  ) async {
    file.parent.createSync(recursive: true);
    const original =
        '{"version":1,"favorites":["roof"],"reserved":[],"progress":{"tide-1":7}}';
    file.writeAsStringSync(original);
    final blocker = Directory('${file.path}.lock')..createSync();
    final temporary = await launch(tester);
    expect(find.textContaining('仅在本窗口有效'), findsOneWidget);
    await temporary.saveProgress('tide-1', 15);
    await temporary.setFavorite('roof', false);
    expect(temporary.progress['tide-1'], 15);
    expect(temporary.favorites, isEmpty);

    blocker.deleteSync();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(file.readAsStringSync(), original);
    final recovered = await launch(tester);
    expect(find.textContaining('仅在本窗口有效'), findsNothing);
    expect(recovered.progress['tide-1'], 7);
    expect(recovered.favorites, {'roof'});
    await tester.runAsync(() => recovered.saveProgress('tide-1', 10));

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = await launch(tester);
    expect(find.textContaining('仅在本窗口有效'), findsNothing);
    expect(reopened.progress['tide-1'], 10);
    expect(reopened.favorites, {'roof'});
    // Unmount the final Lounge before the outer tearDown removes the profile.
    // Windows can still hold the lock file while a disposed widget's queued
    // startup or shutdown work is draining.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await reopened.flush();
      await Future<void>.delayed(const Duration(seconds: 1));
    });
  });

  testWidgets('unavailable profile still opens with a temporary library', (
    tester,
  ) async {
    final blocker = File(file.parent.path)..createSync(recursive: true);
    final library = await launch(tester);
    expect(find.textContaining('仅在本窗口有效'), findsOneWidget);
    expect(find.textContaining('创建片库目录失败'), findsOneWidget);
    expect(find.textContaining(profile.path), findsNothing);
    await library.saveProgress('lantern-1', 4);
    expect(library.progress['lantern-1'], 4);
    expect(blocker.lengthSync(), 0);
  });

  testWidgets('newer library stays intact while home uses temporary data', (
    tester,
  ) async {
    file.parent.createSync(recursive: true);
    const original = '{"version":3,"favorites":["roof"]}';
    file.writeAsStringSync(original);
    final library = await launch(tester);
    expect(find.textContaining('片库版本较新'), findsOneWidget);
    expect(find.textContaining('已备份'), findsNothing);
    expect(find.textContaining('仅在本窗口有效'), findsOneWidget);
    await library.setFollowing('tide', true);
    expect(library.following, {'tide'});
    expect(file.readAsStringSync(), original);
    expect(file.parent.listSync(), hasLength(2));
  });
}
