import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/download_store.dart';

import 'support/download_dialog_test_support.dart';

List<String> get _authorizedIds => [for (var i = 0; i < 12; i++) downloadId(i)];
const _restrictedIds = [hiddenCompletedId, hiddenRunningId];
List<String> get _completedIds => [
  for (final i in [1, 5, 9, 11]) downloadId(i),
];
List<String> get _activityIds => [
  for (final i in [2, 5, 9, 1, 3, 7, 10, 0, 8, 4, 6, 11]) downloadId(i),
];

void main() {
  downloadDialogTest(
    'management searches only visible title and episode text without writes',
    (f) async {
      await f.boot();
      final saved = f.jobsFile.readAsStringSync();
      final queue = f.queueJson;
      expect(
        f.downloads.jobs
            .where((job) => job.sourceId == 'blender')
            .map((job) => job.state)
            .toSet(),
        DownloadState.values.toSet(),
      );
      await f.openManagement();
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      expect(find.text('12 项匹配'), findsOneWidget);
      final dropdown = f.t.widget<DropdownButton<String>>(
        find.byKey(downloadFilterKey),
      );
      expect(dropdown.items!.map((item) => (item.child as Text).data), [
        '全部（12）',
        '等待下载（3）',
        '下载中（1）',
        '已暂停（2）',
        '下载失败（2）',
        '已完成（4）',
      ]);
      await f.query('  bRiGhT ENGLISH  ');
      expect(f.rowIds, [downloadId(1), ..._restrictedIds]);
      expect(find.text('1 项匹配'), findsOneWidget);
      await f.query('  SPECIAL EPISODE  ');
      expect(f.rowIds, [downloadId(0), ..._restrictedIds]);
      await f.query('雨夜');
      expect(f.rowIds, [downloadId(0), ..._restrictedIds]);
      for (final query in ['private-url-token', 'SECRET', 'not-a-match']) {
        await f.query(query);
        expect(f.rowIds, _restrictedIds);
        expect(find.text('0 项匹配'), findsOneWidget);
        expect(find.text('没有匹配的下载任务'), findsOneWidget);
        expect(find.textContaining('隐藏标题'), findsNothing);
        expect(find.textContaining('Hidden Episode'), findsNothing);
      }
      await f.t.tap(find.byTooltip('清空搜索'));
      await f.t.pumpAndSettle();
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      expect(
        f.t.widget<TextField>(find.byKey(downloadQueryKey)).focusNode!.hasFocus,
        isTrue,
      );
      await f.query('   ');
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      for (final state in DownloadState.values) {
        await f.filter(state);
        expect(f.rowIds, [
          for (final job in f.downloads.jobs)
            if (job.sourceId == 'blender' && job.state == state) job.id,
          ..._restrictedIds,
        ]);
      }
      await f.filter(null);
      expect(f.queueJson, queue);
      expect(f.jobsFile.readAsStringSync(), saved);
      await f.close();
    },
  );

  downloadDialogTest(
    'activity order is stable across progress, state, query and filter changes',
    (f) async {
      await f.boot();
      await f.openManagement();
      await f.sort(recent: true);
      final order = [..._activityIds, ..._restrictedIds];
      expect(f.rowIds, order);
      await f.t.runAsync(() async {
        await f.downloads.markProgress(downloadId(0), bytes: 77, total: 100);
        await f.downloads.pause(downloadId(4));
      });
      await f.t.pumpAndSettle();
      expect(f.rowIds, order);
      await f.revealRow(downloadId(0));
      expect(find.text('下载中 · 77/100 字节'), findsOneWidget);
      await f.query('星河旅程');
      expect(f.rowIds, [
        for (final id in _activityIds)
          if (![downloadId(0), downloadId(1), downloadId(11)].contains(id)) id,
        ..._restrictedIds,
      ]);
      await f.query('');
      await f.filter(DownloadState.paused);
      expect(f.rowIds, [
        downloadId(3),
        downloadId(7),
        downloadId(4),
        ..._restrictedIds,
      ]);
      await f.filter(null);
      expect(f.rowIds, order);
      await f.sort(recent: false);
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      await f.sort(recent: true);
      expect(f.rowIds.take(2).toSet(), {downloadId(0), downloadId(4)});
      expect(f.rowIds[2], downloadId(2));
      expect(f.rowIds.skip(3), [
        for (final id in _activityIds)
          if (![downloadId(0), downloadId(2), downloadId(4)].contains(id)) id,
        ..._restrictedIds,
      ]);
      await f.close();
    },
  );

  downloadDialogTest(
    'new jobs append and stable controls keep their task after reordering',
    (f) async {
      await f.boot();
      await f.openManagement();
      await f.sort(recent: true);
      await f.revealRow(downloadId(2));
      await f.t.tap(find.byKey(ValueKey('download-play-${downloadId(2)}')));
      await f.waitFor(
        () =>
            f.downloads.jobs
                .firstWhere((job) => job.id == downloadId(2))
                .state ==
            DownloadState.paused,
      );
      await f.settleDownloads();
      expect(f.rowIds, [..._activityIds, ..._restrictedIds]);
      const added = 'blender-dialog-new';
      await f.t.runAsync(() async {
        await f.downloads.enqueue(
          id: added,
          episodeId: added,
          url: Uri.https('example.invalid', '/new.mp4'),
          filePath: f.mediaFor(added).path,
          sourceId: 'blender',
          title: '新加入的任务',
        );
        await f.downloads.remove(downloadId(1));
      });
      await f.t.pumpAndSettle();
      expect(f.rowIds, [
        for (final id in _activityIds)
          if (id != downloadId(1)) id,
        added,
        ..._restrictedIds,
      ]);
      await f.revealRow(downloadId(0));
      final remove = f.t
          .widget<IconButton>(
            find.byKey(ValueKey('download-delete-${downloadId(0)}')),
          )
          .onPressed!;
      await f.query('新加入');
      remove();
      await f.waitFor(
        () => !f.downloads.jobs.any((job) => job.id == downloadId(0)),
      );
      await f.settleDownloads();
      expect(f.downloads.jobs.any((job) => job.id == downloadId(4)), isTrue);
      expect(f.rowIds, [added, ..._restrictedIds]);
      await f.revealRow(hiddenCompletedId);
      final restricted = f.t.widget<IconButton>(
        find.byKey(const ValueKey('download-play-$hiddenCompletedId')),
      );
      expect(restricted.onPressed, isNull);
      expect(restricted.tooltip, '受限任务不可播放或下载');
      expect((restricted.icon as Icon).icon, Icons.lock_outline);
      await f.revealRow(hiddenRunningId);
      final running = f.t.widget<IconButton>(
        find.byKey(const ValueKey('download-play-$hiddenRunningId')),
      );
      expect(running.onPressed, isNull);
      expect(running.tooltip, restricted.tooltip);
      expect((running.icon as Icon).icon, (restricted.icon as Icon).icon);
      await f.t.tap(
        find.byKey(const ValueKey('download-delete-$hiddenRunningId')),
      );
      await f.waitFor(
        () => !f.downloads.jobs.any((job) => job.id == hiddenRunningId),
      );
      await f.settleDownloads();
      expect(f.rowIds, [added, hiddenCompletedId]);
      await f.close();
    },
  );

  downloadDialogTest(
    'filtering a focused action selects a neighbor and then the query',
    (f) async {
      await f.boot();
      await f.t.runAsync(() async {
        await f.downloads.remove(hiddenCompletedId);
        await f.downloads.remove(hiddenRunningId);
      });
      await f.openManagement();
      await f.focusAction(downloadId(0));
      await f.query('BRIGHT English', keepFocus: true);
      expect(f.rowIds, [downloadId(1)]);
      expect(
        f.t
            .widget<IconButton>(
              find.byKey(ValueKey('download-play-${downloadId(1)}')),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
      await f.query('no-matches', keepFocus: true);
      expect(f.rowIds, isEmpty);
      expect(
        f.t.widget<TextField>(find.byKey(downloadQueryKey)).focusNode!.hasFocus,
        isTrue,
      );
      await f.t.tap(find.byTooltip('清空搜索'));
      await f.t.pumpAndSettle();
      expect(f.rowIds, _authorizedIds);
      await f.close();
    },
  );

  downloadDialogTest(
    'completed keeps first-row autofocus and keyboard access to search',
    (f) async {
      await f.boot();
      await f.openCompleted();
      expect(f.rowIds, _completedIds);
      expect(
        f.t
            .widget<ListTile>(
              find.byKey(ValueKey('downloaded-${downloadId(1)}')),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
      final query = f.t.widget<TextField>(find.byKey(downloadQueryKey));
      for (var i = 0; i < 6 && !query.focusNode!.hasFocus; i++) {
        await f.t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await f.t.sendKeyEvent(LogicalKeyboardKey.tab);
        await f.t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await f.t.pumpAndSettle();
      }
      expect(query.focusNode!.hasFocus, isTrue);
      await f.query('  EPISODE two  ');
      expect(f.rowIds, [downloadId(1)]);
      await f.query(downloadId(11));
      expect(f.rowIds, [downloadId(11)]);
      await f.query('已下载剧集');
      expect(f.rowIds, [downloadId(11)]);
      await f.query('hidden');
      expect(f.rowIds, isEmpty);
      expect(find.text('没有匹配的下载任务'), findsOneWidget);
      await f.t.tap(find.byTooltip('清空搜索'));
      await f.t.pumpAndSettle();
      expect(f.rowIds, _completedIds);
      await f.closeDialog();
      await f.t.sendKeyEvent(LogicalKeyboardKey.enter);
      await f.waitFor(() => find.byKey(downloadQueryKey).evaluate().isNotEmpty);
      await f.t.pumpAndSettle();
      expect(f.rowIds, _completedIds);
      await f.close();
    },
  );

  downloadDialogTest(
    'completed search and sort retain the opening snapshot and active queue',
    (f) async {
      await f.boot();
      await f.openCompleted();
      await f.t.runAsync(() async {
        await f.mediaFor(downloadId(0)).writeAsBytes([1, 2, 3]);
        await f.downloads.complete(downloadId(0), total: 3);
      });
      final queue = f.queueJson;
      final saved = f.jobsFile.readAsStringSync();
      await f.sort(recent: true);
      expect(f.rowIds, [
        for (final i in [5, 9, 1, 11]) downloadId(i),
      ]);
      await f.query('Special Episode');
      expect(f.rowIds, isEmpty);
      await f.query('');
      await f.sort(recent: false);
      expect(f.rowIds, _completedIds);
      expect(f.queueJson, queue);
      expect(f.jobsFile.readAsStringSync(), saved);
      await f.closeDialog();
      await f.t.tap(find.byKey(const ValueKey('recentDownloads')));
      await f.waitFor(() => find.byKey(downloadQueryKey).evaluate().isNotEmpty);
      await f.t.pumpAndSettle();
      expect(f.rowIds, [downloadId(0), ..._completedIds]);
      await f.close();
    },
  );

  downloadDialogTest('searched completed rows still play with zero network', (
    f,
  ) async {
    await f.boot();
    await f.openCompleted();
    await f.sort(recent: true);
    await f.query('  ePiSoDe TwO ');
    await f.t.tap(find.byKey(ValueKey('downloaded-${downloadId(1)}')));
    await f.waitFor(() => f.player.phase == 'playing');
    expect(f.player.episode?.id, downloadId(1));
    expect(f.player.isOfflineFile, isTrue);
    expect(f.openedFiles, [f.mediaFor(downloadId(1)).path]);
    await f.t.sendKeyEvent(LogicalKeyboardKey.escape);
    await f.t.pumpAndSettle();
    await f.waitFor(() => !f.player.canRetrySave);
    await f.close();
  });

  for (final replacement in [true, false]) {
    downloadDialogTest(
      'searched completed rejects another window ${replacement ? 'replacement' : 'unfinished record'}',
      (f) async {
        await f.boot();
        await f.openCompleted();
        await f.sort(recent: true);
        await f.query('episode two');
        final other = DownloadStore(
          f.jobsFile,
          mediaDirectory: f.mediaDirectory,
        );
        addTearDown(other.dispose);
        await f.t.runAsync(() async {
          await other.load();
          if (replacement) {
            await other.remove(downloadId(1));
            await other.enqueue(
              id: downloadId(1),
              episodeId: downloadId(1),
              url: Uri.https('example.invalid', '/replacement.mp4'),
              filePath: f.mediaFor(downloadId(1)).path,
              sourceId: 'blender',
            );
            await f.mediaFor(downloadId(1)).writeAsBytes([1, 2, 3]);
            await other.complete(downloadId(1), total: 3);
          } else {
            await other.pause(downloadId(1));
          }
        });
        await f.t.tap(find.byKey(ValueKey('downloaded-${downloadId(1)}')));
        await f.waitFor(
          () => find.textContaining('下载任务已变更或未完成').evaluate().isNotEmpty,
        );
        expect(f.player.episode, isNull);
        expect(f.openedFiles, isEmpty);
        await f.close();
      },
    );
  }

  downloadDialogTest(
    'source revocation neutralizes rows, counts, activity and stale controls',
    (f) async {
      await f.boot();
      await f.openManagement();
      await f.sort(recent: true);
      await f.focusAction(downloadId(2));
      final pause = f.t
          .widget<IconButton>(
            find.byKey(ValueKey('download-play-${downloadId(2)}')),
          )
          .onPressed!;
      final queue = f.queueJson;
      await f.changeViewer((viewer) => viewer.copyWith(sources: {}));
      expect(
        f.t
            .widget<IconButton>(
              find.byKey(ValueKey('download-delete-${downloadId(2)}')),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
      pause();
      await f.t.pumpAndSettle();
      expect(f.queueJson, queue);
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      expect(find.text('0 项匹配'), findsOneWidget);
      expect(find.textContaining('星河旅程'), findsNothing);
      expect(find.textContaining(downloadLongEnglishTitle), findsNothing);
      expect(find.textContaining('下载中 ·'), findsNothing);
      final dropdown = f.t.widget<DropdownButton<String>>(
        find.byKey(downloadFilterKey),
      );
      expect(dropdown.items!.map((item) => (item.child as Text).data), [
        '全部（0）',
        '等待下载（0）',
        '下载中（0）',
        '已暂停（0）',
        '下载失败（0）',
        '已完成（0）',
      ]);
      await f.query('BRIGHT');
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      await f.filter(DownloadState.completed);
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      await f.sort(recent: false);
      await f.sort(recent: true);
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      await f.close();
    },
  );

  downloadDialogTest(
    'source revocation dismisses an expanded state menu and its old counts',
    (f) async {
      await f.boot();
      await f.openManagement();
      await f.t.tap(find.byKey(downloadFilterKey));
      await f.t.pumpAndSettle();
      expect(find.text('全部（12）'), findsWidgets);
      expect(find.text('已完成（4）'), findsOneWidget);
      await f.changeViewer((viewer) => viewer.copyWith(sources: {}));
      expect(find.text('全部（12）'), findsNothing);
      expect(find.text('已完成（4）'), findsNothing);
      expect(find.text('全部（0）'), findsOneWidget);
      expect(f.rowIds, [..._authorizedIds, ..._restrictedIds]);
      await f.close();
    },
  );

  downloadDialogTest(
    'download revocation hides controls and prevents a stale delete',
    (f) async {
      await f.boot();
      await f.openManagement();
      await f.revealRow(downloadId(0));
      final remove = f.t
          .widget<IconButton>(
            find.byKey(ValueKey('download-delete-${downloadId(0)}')),
          )
          .onPressed!;
      final queue = f.queueJson;
      await f.query('BRIGHT');
      await f.changeViewer((viewer) => viewer.copyWith(allowDownloads: false));
      remove();
      await f.t.pumpAndSettle();
      expect(find.textContaining('下载权限已变更'), findsOneWidget);
      expect(find.byKey(downloadQueryKey), findsNothing);
      expect(find.byKey(downloadFilterKey), findsNothing);
      expect(find.textContaining(downloadLongEnglishTitle), findsNothing);
      expect(f.rowIds, isEmpty);
      expect(f.queueJson, queue);
      await f.t.sendKeyEvent(LogicalKeyboardKey.enter);
      await f.t.pumpAndSettle();
      expect(find.textContaining('下载权限已变更'), findsNothing);
      await f.close();
    },
  );

  for (final sortMenu in [false, true]) {
    downloadDialogTest(
      'download revocation dismisses an expanded ${sortMenu ? 'sort' : 'state'} menu and keeps keyboard exit',
      (f) async {
        await f.boot();
        await f.openManagement();
        await f.t.tap(
          find.byKey(sortMenu ? downloadSortKey : downloadFilterKey),
        );
        await f.t.pumpAndSettle();
        expect(find.text(sortMenu ? '最近活动' : '已完成（4）'), findsOneWidget);
        await f.changeViewer(
          (viewer) => viewer.copyWith(allowDownloads: false),
        );
        expect(find.textContaining('下载权限已变更'), findsOneWidget);
        expect(find.byKey(downloadFilterKey), findsNothing);
        expect(find.byKey(downloadSortKey), findsNothing);
        expect(find.text('全部（12）'), findsNothing);
        expect(find.text('已完成（4）'), findsNothing);
        expect(find.text('最近活动'), findsNothing);
        await f.t.sendKeyEvent(LogicalKeyboardKey.enter);
        await f.t.pumpAndSettle();
        expect(find.textContaining('下载权限已变更'), findsNothing);
        await f.close();
      },
    );
  }

  downloadDialogTest(
    'profile switching rejects a searched and sorted completed callback',
    (f) async {
      await f.boot();
      await f.openCompleted();
      await f.sort(recent: true);
      await f.query('episode two');
      final select = f.t
          .widget<ListTile>(find.byKey(ValueKey('downloaded-${downloadId(1)}')))
          .onTap!;
      await f.t.runAsync(() => f.profiles.switchTo('admin'));
      select();
      await f.t.pumpAndSettle();
      expect(find.byKey(downloadQueryKey), findsNothing);
      expect(f.player.episode, isNull);
      expect(f.openedFiles, isEmpty);
      await f.close();
    },
  );

  downloadDialogTest(
    'empty management and completed dialogs keep keyboard exit',
    (f) async {
      await f.boot(empty: true);
      await f.openManagement();
      expect(find.text('还没有下载任务'), findsOneWidget);
      expect(f.rowIds, isEmpty);
      await f.t.sendKeyEvent(LogicalKeyboardKey.enter);
      await f.t.pumpAndSettle();
      expect(find.byKey(downloadQueryKey), findsNothing);
      await f.openCompleted();
      expect(find.text('暂无可播放的已下载剧集'), findsOneWidget);
      await f.t.sendKeyEvent(LogicalKeyboardKey.enter);
      await f.t.pumpAndSettle();
      expect(find.byKey(downloadQueryKey), findsNothing);
      await f.close();
    },
  );

  for (final size in const [Size(750, 404), Size(1264, 681), Size(1280, 720)]) {
    downloadDialogTest('download controls and empty results fit $size', (
      f,
    ) async {
      f.t.view.devicePixelRatio = 1;
      f.t.view.physicalSize = size;
      addTearDown(f.t.view.resetPhysicalSize);
      addTearDown(f.t.view.resetDevicePixelRatio);
      await f.boot();
      await f.openManagement();
      await f.query('雨夜');
      expect(find.textContaining(downloadLongChineseTitle), findsOneWidget);
      expect(f.t.takeException(), isNull);
      await f.filter(DownloadState.completed);
      expect(find.text('没有匹配的下载任务'), findsOneWidget);
      await f.t.tap(find.byTooltip('清空搜索'));
      await f.t.pumpAndSettle();
      await f.sort(recent: true);
      expect(f.t.takeException(), isNull);
      await f.closeDialog();
      await f.openCompleted();
      await f.query('BRIGHT English');
      expect(find.text(downloadLongEnglishTitle), findsOneWidget);
      await f.query('no-match');
      expect(find.text('没有匹配的下载任务'), findsOneWidget);
      await f.t.tap(find.byTooltip('清空搜索'));
      await f.t.pumpAndSettle();
      expect(f.rowIds, _completedIds);
      expect(f.t.takeException(), isNull);
      await f.closeDialog();
      await f.t.sendKeyEvent(LogicalKeyboardKey.enter);
      await f.waitFor(() => find.byKey(downloadQueryKey).evaluate().isNotEmpty);
      await f.t.pumpAndSettle();
      expect(
        f.t
            .widget<ListTile>(
              find.byKey(ValueKey('downloaded-${downloadId(1)}')),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
      final query = f.t.widget<TextField>(find.byKey(downloadQueryKey));
      for (var i = 0; i < 6 && !query.focusNode!.hasFocus; i++) {
        await f.t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await f.t.sendKeyEvent(LogicalKeyboardKey.tab);
        await f.t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await f.t.pumpAndSettle();
      }
      expect(query.focusNode!.hasFocus, isTrue);
      await f.close();
    });
  }
}
