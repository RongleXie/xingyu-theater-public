import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/crash_evidence.dart';
import 'package:xingyu/download_store.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/profile_store.dart';
import 'package:xingyu/system_media_session.dart';

import 'test_decoder.dart';

const downloadQueryKey = ValueKey('downloadQuery');
const downloadSortKey = ValueKey('downloadSort');
const downloadFilterKey = ValueKey('downloadStateFilter');
const hiddenCompletedId = 'hg-hidden-done';
const hiddenRunningId = 'hg-hidden-running';
const downloadLongChineseTitle = '长夜星河里的漫长旅程与沿途风景，这是一段需要在小屏幕上保持单行显示的中文标题';
const downloadLongEnglishTitle =
    'BRIGHT English Journey Across Mountains and Oceans With a Very Long Title';

String downloadId(int index) =>
    'blender-dialog-${index.toString().padLeft(2, '0')}';

void downloadDialogTest(
  String description,
  Future<void> Function(DownloadDialogFixture fixture) body,
) {
  testWidgets(description, (tester) async {
    final fixture = DownloadDialogFixture(tester);
    await HttpOverrides.runZoned(() async {
      try {
        await body(fixture);
      } finally {
        await fixture._unmount();
      }
    }, createHttpClient: (_) => _NoNetworkClient(fixture.unexpectedNetwork));
  });
}

class _NoNetworkClient implements HttpClient {
  _NoNetworkClient(this.onRequest);

  final Never Function() onRequest;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter || invocation.memberName == #close) return null;
    if ({
      #open,
      #openUrl,
      #get,
      #getUrl,
      #post,
      #postUrl,
      #put,
      #putUrl,
      #delete,
      #deleteUrl,
      #head,
      #headUrl,
      #patch,
      #patchUrl,
    }.contains(invocation.memberName)) {
      onRequest();
    }
    return super.noSuchMethod(invocation);
  }
}

class DownloadDialogFixture {
  DownloadDialogFixture(this.t);

  final WidgetTester t;
  late final ProfileStore profiles;
  late final Library library;
  late final DownloadStore downloads;
  late final Playback player;
  late final Directory mediaDirectory;
  late final File jobsFile;
  final openedFiles = <String>[];
  var networkCalls = 0;
  CrashEvidenceStore? _crashEvidence;
  var _booted = false;
  var _closed = false;

  Never unexpectedNetwork() {
    networkCalls++;
    throw StateError('unexpected download-dialog network request');
  }

  File mediaFor(String id) =>
      File.fromUri(mediaDirectory.uri.resolve('$id.mp4'));

  Future<void> boot({bool empty = false, Key? captureKey}) async {
    final root = Directory.systemTemp.createTempSync('xingyu-download-dialog-');
    addTearDown(() => root.delete(recursive: true));
    profiles = ProfileStore(File.fromUri(root.uri.resolve('profiles.json')));
    addTearDown(profiles.dispose);
    final libraryFile = profiles.libraryFileFor('viewer');
    library = Library(libraryFile);
    jobsFile = library.downloadsFile!;
    mediaDirectory = Directory.fromUri(
      libraryFile.parent.uri.resolve('downloads/'),
    );
    await t.runAsync(() async {
      await profiles.load();
      await profiles.add(
        const UserProfile(id: 'viewer', name: '观众', sources: {'blender'}),
      );
      await profiles.switchTo('viewer');
      await mediaDirectory.create(recursive: true);
      const states = [
        DownloadState.queued,
        DownloadState.completed,
        DownloadState.paused,
        DownloadState.paused,
        DownloadState.failed,
        DownloadState.completed,
        DownloadState.queued,
        DownloadState.paused,
        DownloadState.failed,
        DownloadState.completed,
        DownloadState.queued,
        DownloadState.completed,
      ];
      const timestamps = [100, 300, 400, 300, 0, 500, 0, 300, 100, 500, 200, 0];
      final jobs = <Map<String, Object?>>[];
      if (!empty) {
        for (var i = 0; i < states.length; i++) {
          final id = downloadId(i);
          final completed = states[i] == DownloadState.completed;
          final job = DownloadJob(
            id: id,
            episodeId: id,
            url: Uri.https('example.invalid', '/private-url-token/$id.mp4'),
            filePath: mediaFor(id).path,
            sourceId: 'blender',
            title: switch (i) {
              0 => downloadLongChineseTitle,
              1 => downloadLongEnglishTitle,
              11 => '',
              _ => '星河旅程 $i',
            },
            episodeTitle: switch (i) {
              0 => 'Special Episode 雨夜',
              1 => 'Episode TWO 山海',
              11 => '',
              _ => '第 $i 集',
            },
            state: states[i],
            bytes: completed ? 3 : i,
            total: completed ? 3 : 100,
            updatedAt: timestamps[i],
          );
          final json = job.toJson();
          if (i == 6) json.remove('updatedAt');
          jobs.add(json);
          if (completed) await mediaFor(id).writeAsBytes([1, 2, 3]);
        }
        for (final id in [hiddenCompletedId, hiddenRunningId]) {
          final completed = id == hiddenCompletedId;
          jobs.add(
            DownloadJob(
              id: id,
              episodeId: id,
              url: Uri.https('example.invalid', '/$id.mp4'),
              filePath: mediaFor(id).path,
              sourceId: 'hongguo',
              title: '隐藏标题 SECRET $id',
              episodeTitle: 'Hidden Episode 机密',
              state: completed ? DownloadState.completed : DownloadState.paused,
              bytes: completed ? 3 : 1,
              total: 3,
              updatedAt: 9999999999999,
            ).toJson(),
          );
          if (completed) await mediaFor(id).writeAsBytes([1, 2, 3]);
        }
      }
      await jobsFile.writeAsString(jsonEncode({'version': 1, 'jobs': jobs}));
      await library.load();
    });
    final catalog = Catalog.parse(
      File('assets/catalog.json').readAsStringSync(),
    );
    final source = BlenderSource(fetch: (_) => unexpectedNetwork());
    player = Playback(
      library,
      catalog,
      source: source,
      systemMediaSession: const UnsupportedPlaybackMediaSession(),
      networkFactory: (_) => unexpectedNetwork(),
      networkFactoryWithHeaders: (_, _) => unexpectedNetwork(),
      fileFactory: (file) {
        openedFiles.add(file.path);
        return TestDecoder();
      },
    );
    final theater = Theater(
      home: Lounge(
        catalog: catalog,
        library: library,
        profileStore: profiles,
        player: player,
        source: source,
        html: '',
        localOnly: true,
      ),
    );
    await t.pumpWidget(
      captureKey == null
          ? theater
          : RepaintBoundary(key: captureKey, child: theater),
    );
    final dynamic state = t.state(find.byType(Lounge));
    downloads = state.downloads as DownloadStore;
    _crashEvidence = state.crashEvidence as CrashEvidenceStore?;
    _booted = true;
    addTearDown(_unmount);
    await t.pumpAndSettle();
    await waitFor(() => downloads.jobs.length == (empty ? 0 : 14));
    if (!empty) {
      // Produce running labels after startup's orphaned-transfer recovery.
      await t.runAsync(() async {
        await downloads.markProgress(downloadId(2), bytes: 20, total: 100);
        await downloads.markProgress(hiddenRunningId, bytes: 1, total: 3);
      });
      await t.pumpAndSettle();
    }
  }

  Future<void> waitFor(bool Function() ready) async {
    for (var i = 0; i < 200 && !ready(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(ready(), isTrue);
  }

  Future<void> _waitForCompletion(Future<void> operation) async {
    var settled = false;
    Object? failure;
    StackTrace? trace;
    operation.then<void>(
      (_) {
        settled = true;
      },
      onError: (Object error, StackTrace stack) {
        failure = error;
        trace = stack;
        settled = true;
      },
    );
    await waitFor(() => settled);
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
  }

  Future<void> settleDownloads() async {
    // UI actions start in the widget clock's zone. Keep pumping until their
    // queue tail completes before waiting for a new disk operation in runAsync.
    await _waitForCompletion(downloads.flush());
    await t.pumpAndSettle();
  }

  Future<void> openManagement() async {
    await t.tap(find.byKey(const ValueKey('action-3')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('下载任务'));
    await t.tap(find.text('下载任务'));
    await t.pumpAndSettle();
    expect(find.byKey(downloadFilterKey), findsOneWidget);
  }

  Future<void> openCompleted() async {
    await t.tap(find.text('最近观看'));
    await t.pumpAndSettle();
    t
        .widget<TextButton>(find.byKey(const ValueKey('recentDownloads')))
        .focusNode!
        .requestFocus();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await waitFor(() => find.byKey(downloadQueryKey).evaluate().isNotEmpty);
    await t.pumpAndSettle();
    expect(find.byKey(downloadFilterKey), findsNothing);
    expect(find.byTooltip('删除下载'), findsNothing);
  }

  List<String> get rowIds {
    final result = find.byKey(const ValueKey('downloadResults'));
    if (result.evaluate().isEmpty) return [];
    final list = t.widget<ListView>(result);
    final delegate = list.childrenDelegate as SliverChildBuilderDelegate;
    return [
      for (var i = 0; i < delegate.childCount!; i++)
        ((delegate.builder(t.element(result), i) as KeyedSubtree).key
                as ValueKey<String>)
            .value,
    ];
  }

  Future<void> query(String text, {bool keepFocus = false}) async {
    if (keepFocus) {
      t.widget<TextField>(find.byKey(downloadQueryKey)).controller!.text = text;
    } else {
      await t.enterText(find.byKey(downloadQueryKey), text);
    }
    await t.pumpAndSettle();
  }

  Future<void> sort({required bool recent}) async {
    await t.tap(find.byKey(downloadSortKey));
    await t.pumpAndSettle();
    await t.tap(find.text(recent ? '最近活动' : '原顺序').last);
    await t.pumpAndSettle();
  }

  Future<void> filter(DownloadState? state) async {
    final dropdown = t.widget<DropdownButton<String>>(
      find.byKey(downloadFilterKey),
    );
    final item = dropdown.items!.firstWhere(
      (item) => item.value == (state?.name ?? 'all'),
    );
    final text = (item.child as Text).data!;
    await t.tap(find.byKey(downloadFilterKey));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text(text).last);
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  Future<void> revealRow(String id) async {
    final index = rowIds.indexOf(id);
    expect(index, greaterThanOrEqualTo(0));
    final list = t.widget<ListView>(
      find.byKey(const ValueKey('downloadResults')),
    );
    final controller = list.controller!;
    controller.jumpTo(
      (index * list.itemExtent!).clamp(
        0.0,
        controller.position.maxScrollExtent,
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> focusAction(String id, {bool delete = false}) async {
    await revealRow(id);
    t
        .widget<IconButton>(
          find.byKey(ValueKey('download-${delete ? 'delete' : 'play'}-$id')),
        )
        .focusNode!
        .requestFocus();
    await t.pumpAndSettle();
  }

  Future<void> changeViewer(UserProfile Function(UserProfile) change) async {
    await t.runAsync(() async {
      final admin = ProfileStore(profiles.file);
      try {
        await admin.load();
        await admin.switchTo('admin');
        await admin.update(change(admin.profile('viewer')!));
        await admin.switchTo('viewer');
        await profiles.load();
      } finally {
        admin.dispose();
      }
    });
    await t.pumpAndSettle();
  }

  Future<void> closeDialog() async {
    await t.tap(find.text('关闭'));
    await t.pumpAndSettle();
  }

  String get queueJson =>
      jsonEncode([for (final job in downloads.jobs) job.toJson()]);

  Future<void> _unmount() async {
    if (_closed || !_booted) return;
    _closed = true;
    try {
      await settleDownloads();
      await _waitForCompletion(player.close());
      await _waitForCompletion(library.flush());
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      // Lounge.dispose also schedules asynchronous release and save work.
      await settleDownloads();
      await _waitForCompletion(library.flush());
      // Framework errors may have queued crash evidence before unmounting.
      // read() is a same-path queue barrier and releases its own file lock.
      final evidence = _crashEvidence;
      if (evidence != null) {
        await _waitForCompletion(evidence.read().then<void>((_) {}));
      }
    }
  }

  Future<void> close() async {
    expect(networkCalls, 0);
    await _unmount();
    expect(t.takeException(), isNull);
  }
}
