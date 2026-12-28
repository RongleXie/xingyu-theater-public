import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show IconButton, ListTile;
import 'package:xingyu/catalog.dart';
import 'package:xingyu/download_store.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/profile_store.dart';
import 'package:xingyu/system_media_session.dart';

import 'support/test_decoder.dart';

const _episode = 'blender-offline';
const _title = '已经下载且可以离线观看的长标题剧集，屏幕较小时也可使用遥控器打开播放';
const _entry = ValueKey('recentDownloads');
const _row = ValueKey('downloaded-$_episode');

class _OfflineFixture {
  _OfflineFixture(this.t);
  final WidgetTester t;
  late final ProfileStore profiles;
  late final DownloadStore downloads;
  late final Playback player;
  late final File media;
  final files = <String>[];
  var networkCalls = 0;

  Never _unexpectedNetwork() {
    networkCalls++;
    throw StateError('unexpected network access');
  }

  Future<void> boot({bool playable = true}) async {
    final root = Directory.systemTemp.createTempSync('xingyu-offline-');
    addTearDown(() => root.delete(recursive: true));
    profiles = ProfileStore(File.fromUri(root.uri.resolve('profiles.json')));
    addTearDown(profiles.dispose);
    final path = profiles.libraryFileFor('viewer');
    final directory = Directory.fromUri(path.parent.uri.resolve('downloads/'));
    File fileFor(String id) => File.fromUri(directory.uri.resolve('$id.mp4'));
    media = fileFor(_episode);
    final reopened = Library(path);
    await t.runAsync(() async {
      // The store's initial queue future must run on the same clock as disk I/O.
      downloads = DownloadStore(
        reopened.downloadsFile!,
        mediaDirectory: directory,
      );
      await profiles.load();
      await profiles.add(
        const UserProfile(id: 'viewer', name: '观众', sources: {'blender'}),
      );
      await profiles.switchTo('viewer');
      await directory.create(recursive: true);
      for (final id in [if (playable) _episode, 'hg-123-1', 'blender-queued']) {
        await downloads.enqueue(
          id: id,
          episodeId: id,
          url: Uri.https('example.invalid', '/$id.mp4'),
          filePath: fileFor(id).path,
          sourceId: id == 'hg-123-1' ? 'hongguo' : 'blender',
          title: id == _episode ? _title : id,
          episodeTitle: id == _episode ? '第 1 集' : '',
        );
        if (id == 'blender-queued') continue;
        await fileFor(id).writeAsBytes([1, 2, 3]);
        await downloads.complete(id, total: 3);
      }
      if (playable) {
        final original = Library(path);
        await original.saveProgress(_episode, 8);
        original.dispose();
      }
      await reopened.load();
    });
    addTearDown(downloads.dispose);

    final catalog = Catalog.parse(
      File('assets/catalog.json').readAsStringSync(),
    );
    final source = BlenderSource(fetch: (_) => _unexpectedNetwork());
    player = Playback(
      reopened,
      catalog,
      source: source,
      systemMediaSession: const UnsupportedPlaybackMediaSession(),
      networkFactory: (_) => _unexpectedNetwork(),
      networkFactoryWithHeaders: (_, _) => _unexpectedNetwork(),
      fileFactory: (file) {
        files.add(file.path);
        return TestDecoder();
      },
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: reopened,
          profileStore: profiles,
          player: player,
          source: source,
          html: '',
          localOnly: true,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  // Disk callbacks run on real time while widget animations use the fake clock.
  Future<void> waitFor(bool Function() ready) async {
    for (var i = 0; i < 200 && !ready(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(ready(), isTrue);
  }

  Future<void> openRecent({bool empty = false}) async {
    await t.tap(find.text('最近观看'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(_entry));
    final target = empty ? find.text('暂无可播放的已下载剧集') : find.byKey(_row);
    await waitFor(() => target.evaluate().isNotEmpty);
    await t.pumpAndSettle();
    expect(find.text('hg-123-1'), findsNothing);
    expect(find.text('blender-queued'), findsNothing);
    expect(find.byTooltip('删除下载'), findsNothing);
  }

  Future<void> close({bool played = false}) async {
    expect(files, [if (played) media.path]);
    expect(networkCalls, 0);
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  testWidgets('settings keeps task controls and reports a missing file', (
    t,
  ) async {
    final f = _OfflineFixture(t);
    await f.boot();
    await t.tap(find.byKey(const ValueKey('action-3')));
    await t.pumpAndSettle();
    final entry = find.text('下载任务');
    await t.ensureVisible(entry);
    await t.pumpAndSettle();
    Future<void> openDownload() async {
      await t.tap(entry);
      await t.pumpAndSettle();
      final denied = find.widgetWithText(ListTile, '当前用户无权访问该来源');
      await f.waitFor(() => denied.evaluate().isNotEmpty);
      expect(find.text('hg-123-1'), findsNothing);
      final buttons = find.descendant(
        of: denied,
        matching: find.byType(IconButton),
      );
      expect(t.widget<IconButton>(buttons.first).onPressed, isNull);
      expect(find.byTooltip('删除下载'), findsWidgets);
      await t.tap(find.byTooltip('播放下载').first);
      await t.pump();
    }

    await openDownload();
    await f.waitFor(() => f.player.phase == 'playing');
    await t.pumpAndSettle();
    expect(f.player.episode?.id, _episode);
    expect(f.player.position, 8);
    expect(f.player.isOfflineFile, isTrue);
    expect(find.textContaining('离线播放'), findsOneWidget);
    expect(find.text('下一集'), findsNothing);
    await t.tap(find.text('返回设置'));
    await t.pumpAndSettle();
    await f.waitFor(() => !f.player.canRetrySave);
    await t.runAsync(() => f.media.delete());
    await openDownload();
    final missing = find.textContaining('下载文件缺失');
    await f.waitFor(() => missing.evaluate().isNotEmpty);
    expect(f.player.episode, isNull);
    await f.close(played: true);
  });

  testWidgets('recent opens only local completed episodes and restores focus', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.view.physicalSize = const Size(750, 404);
    final f = _OfflineFixture(t);
    await f.boot();
    await f.openRecent();
    for (final size in const [
      Size(750, 404),
      Size(1264, 681),
      Size(1280, 720),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      expect(find.text('第 1 集'), findsOneWidget);
      expect(find.text('续播 0:08'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await f.waitFor(() => f.player.phase == 'playing');
    await t.pumpAndSettle();
    expect(f.player.episode?.id, _episode);
    expect(f.player.position, 8);
    expect(f.player.isOfflineFile, isTrue);
    expect(find.text('下一集'), findsNothing);
    expect(find.text('返回最近观看'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await f.waitFor(() => !f.player.canRetrySave);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await f.waitFor(() => find.byKey(_row).evaluate().isNotEmpty);
    await t.pumpAndSettle();
    await t.runAsync(() => f.media.writeAsBytes([1]));
    await t.tap(find.byKey(_row));
    final broken = find.textContaining('不完整，请删除任务后重新下载');
    await f.waitFor(() => broken.evaluate().isNotEmpty);
    expect(f.player.episode, isNull);
    await f.close(played: true);
  });

  testWidgets('recent uses the window checkpoint after a disk failure', (
    t,
  ) async {
    final f = _OfflineFixture(t);
    await f.boot();
    final file = f.profiles.libraryFileFor('viewer');
    final original = file.readAsStringSync();
    Directory('${file.path}.tmp').createSync();
    await f.openRecent();
    expect(find.text('续播 0:08'), findsOneWidget);
    await t.tap(find.byKey(_row));
    await f.waitFor(() => f.player.phase == 'playing');
    expect(f.player.temporaryNotice, isNotNull);
    await f.player.seek(13);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.tap(find.byKey(_entry));
    await f.waitFor(() => find.byKey(_row).evaluate().isNotEmpty);
    await t.pumpAndSettle();
    expect(find.text('续播 0:13'), findsOneWidget);
    expect(file.readAsStringSync(), original);
    await f.close(played: true);
  });

  testWidgets('recent has a keyboard exit when no downloads are eligible', (
    t,
  ) async {
    final f = _OfflineFixture(t);
    await f.boot(playable: false);
    await f.openRecent(empty: true);
    expect(find.byType(ListTile), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('暂无可播放的已下载剧集'), findsNothing);
    expect(find.byKey(_entry), findsOneWidget);
    await f.close();
  });

  testWidgets(
    'recent rejects a job deleted by another window before playback',
    (t) async {
      final f = _OfflineFixture(t);
      await f.boot();
      await f.openRecent();
      await t.runAsync(() => f.downloads.remove(_episode));
      await t.tap(find.byKey(_row));
      final changed = find.textContaining('下载任务已变更或未完成');
      await f.waitFor(() => changed.evaluate().isNotEmpty);
      expect(f.player.episode, isNull);
      await t.pumpAndSettle();
      await t.tap(find.byKey(_entry));
      await f.waitFor(() => find.text('暂无可播放的已下载剧集').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      expect(find.byKey(_row), findsNothing);
      await t.tap(find.text('关闭'));
      await t.pumpAndSettle();
      await f.close();
    },
  );

  testWidgets(
    'recent can play an episode completed in another window after startup',
    (t) async {
      final f = _OfflineFixture(t);
      await f.boot(playable: false);
      await f.openRecent(empty: true);
      await t.tap(find.text('关闭'));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await f.downloads.enqueue(
          id: _episode,
          episodeId: _episode,
          url: Uri.https('example.invalid', '/$_episode.mp4'),
          filePath: f.media.path,
          sourceId: 'blender',
        );
        await f.media.writeAsBytes([1, 2, 3]);
        await f.downloads.complete(_episode, total: 3);
      });
      await t.tap(find.byKey(_entry));
      await f.waitFor(() => find.byKey(_row).evaluate().isNotEmpty);
      await t.pumpAndSettle();
      expect(find.text('已下载剧集'), findsOneWidget);
      await t.tap(find.byKey(_row));
      await f.waitFor(() => f.player.phase == 'playing');
      await t.pumpAndSettle();
      expect(f.player.isOfflineFile, isTrue);
      expect(f.player.episode?.id, _episode);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await f.waitFor(() => !f.player.canRetrySave);
      await f.close(played: true);
    },
  );

  testWidgets('recent hides open rows when download permission is revoked', (
    t,
  ) async {
    final f = _OfflineFixture(t);
    await f.boot();
    await f.openRecent();
    await t.runAsync(() async {
      final admin = ProfileStore(f.profiles.file);
      try {
        await admin.load();
        await admin.switchTo('admin');
        await admin.update(
          admin.profile('viewer')!.copyWith(allowDownloads: false),
        );
        await admin.switchTo('viewer');
        await f.profiles.load();
      } finally {
        admin.dispose();
      }
    });
    await t.pumpAndSettle();
    expect(find.textContaining('下载权限已变更'), findsOneWidget);
    expect(find.textContaining(_title), findsNothing);
    expect(find.byKey(_row), findsNothing);
    await t.tap(find.text('关闭'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(_entry));
    await t.pumpAndSettle();
    expect(find.text('当前用户没有下载权限'), findsOneWidget);
    await f.close();
  });

  testWidgets(
    'recent discards a selection after switching to another profile',
    (t) async {
      final f = _OfflineFixture(t);
      await f.boot();
      await f.openRecent();
      final select = t.widget<ListTile>(find.byKey(_row)).onTap!;
      await t.runAsync(() => f.profiles.switchTo('admin'));
      // The original row can still fire before the new profile's next frame.
      select();
      await t.pumpAndSettle();
      expect(find.byKey(_row), findsNothing);
      expect(f.player.episode, isNull);
      await f.close();
    },
  );
}
