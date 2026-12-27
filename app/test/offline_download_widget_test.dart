import 'dart:io';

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

void main() {
  testWidgets(
    'download list resumes a local episode and reports a missing file',
    (t) async {
      final root = Directory.systemTemp.createTempSync('xingyu-offline-');
      addTearDown(() => root.delete(recursive: true));
      final profiles = ProfileStore(
        File.fromUri(root.uri.resolve('profiles.json')),
      );
      addTearDown(profiles.dispose);
      final path = profiles.libraryFileFor('viewer');
      final directory = Directory.fromUri(
        path.parent.uri.resolve('downloads/'),
      );
      File media(String id) => File.fromUri(directory.uri.resolve('$id.mp4'));
      const episode = 'blender-offline';
      final reopened = Library(path);
      await t.runAsync(() async {
        await profiles.load();
        await profiles.add(
          const UserProfile(id: 'viewer', name: '观众', sources: {'blender'}),
        );
        await profiles.switchTo('viewer');
        await directory.create(recursive: true);
        final original = Library(path);
        final downloads = DownloadStore(
          original.downloadsFile!,
          mediaDirectory: directory,
        );
        for (final id in [episode, 'hg-123-1']) {
          await media(id).writeAsBytes([1, 2, 3]);
          await downloads.enqueue(
            id: id,
            episodeId: id,
            url: Uri.https('example.invalid', '/$id.mp4'),
            filePath: media(id).path,
            sourceId: id == episode ? 'blender' : 'hongguo',
            title: id,
          );
          await downloads.complete(id, total: 3);
        }
        downloads.dispose();
        await original.saveProgress(episode, 8);
        original.dispose();
        await reopened.load();
      });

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

      final catalog = Catalog.parse(
        File('assets/catalog.json').readAsStringSync(),
      );
      final files = <String>[];
      var networkCalls = 0;
      Never unexpectedNetwork() {
        networkCalls++;
        throw StateError('unexpected network access');
      }

      final source = BlenderSource(fetch: (_) => unexpectedNetwork());
      final player = Playback(
        reopened,
        catalog,
        source: source,
        systemMediaSession: const UnsupportedPlaybackMediaSession(),
        networkFactory: (_) => unexpectedNetwork(),
        networkFactoryWithHeaders: (_, _) => unexpectedNetwork(),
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
      await t.tap(find.byKey(const ValueKey('action-3')));
      await t.pumpAndSettle();
      final entry = find.text('下载任务');
      await t.ensureVisible(entry);
      await t.pumpAndSettle();
      Future<void> openDownload() async {
        await t.tap(entry);
        await t.pumpAndSettle();
        final denied = find.widgetWithText(ListTile, '当前用户无权访问该来源');
        await waitFor(() => denied.evaluate().isNotEmpty);
        final buttons = find.descendant(
          of: denied,
          matching: find.byType(IconButton),
        );
        expect(t.widget<IconButton>(buttons.first).onPressed, isNull);
        await t.tap(find.byTooltip('播放下载').first);
        await t.pump();
      }

      await openDownload();
      await waitFor(() => player.phase == 'playing');
      await t.pumpAndSettle();
      expect(player.episode?.id, episode);
      expect(player.position, 8);
      expect(player.isOfflineFile, isTrue);
      expect(find.textContaining('离线播放'), findsOneWidget);
      expect(find.text('下一集'), findsNothing);
      await t.tap(find.text('返回设置'));
      await t.pumpAndSettle();
      await waitFor(() => !player.canRetrySave);
      await t.runAsync(() => media(episode).delete());
      await openDownload();
      final missing = find.textContaining('下载文件缺失');
      await waitFor(() => missing.evaluate().isNotEmpty);
      expect(player.episode, isNull);
      expect(files, [media(episode).path]);
      expect(networkCalls, 0);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
