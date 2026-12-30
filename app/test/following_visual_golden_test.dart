import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_feed.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';

import 'support/visual_test_support.dart';

const _sizes = [Size(1264, 681), Size(1280, 720), Size(750, 404)];
const _posterUrl = 'https://p3-novel.byteimg.com/novel-pic/visual-follow.jpg';
final _checkedAt = DateTime(2026, 12, 30, 9, 7);
const _cacheCard = <String, Object>{
  'id': '100',
  'title': '追剧测试',
  'posterUrl': _posterUrl,
};

enum _FollowingScreen { empty, loading, cachedFailure, coldFailure, badge }

class _FollowingSource extends HongguoSource {
  _FollowingSource(this.screen);
  final _FollowingScreen screen;
  final pending = Completer<String>();
  final detailStarted = Completer<void>();
  final detailFinished = Completer<void>();

  @override
  Future<List<HongguoCard>> rank(String slug) async => [
    HongguoCard(id: '100', title: '追剧测试', posterUrl: Uri.parse(_posterUrl)),
  ];

  @override
  Future<Drama> detail(String seriesId) async {
    if (!detailStarted.isCompleted) detailStarted.complete();
    try {
      if (screen == _FollowingScreen.loading) await pending.future;
      if (screen == _FollowingScreen.cachedFailure ||
          screen == _FollowingScreen.coldFailure) {
        throw const SocketException('following fixture offline');
      }
      return Drama.online(
        id: 'hg-$seriesId',
        title: '追剧测试',
        genre: '都市短剧',
        pinyin: 'zhui ju ce shi',
        summary: '追剧更新视觉 fixture',
        posterUrl: Uri.parse(_posterUrl),
        sourceId: 'hongguo',
        episodes: [
          for (var number = 1; number <= 3; number++)
            Episode.online(
              id: 'hg-$seriesId-$number',
              title: '第$number集',
              remoteId: seriesId,
              sourceId: 'hongguo',
              sourceUrl: Uri.https('hongguoduanju.com', '/player/$seriesId'),
            ),
        ],
      );
    } finally {
      if (!detailFinished.isCompleted) detailFinished.complete();
    }
  }
}

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 8; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _focus(WidgetTester tester, Finder target) async {
  final text = find.descendant(of: target, matching: find.byType(Text));
  final element = tester.element(text.first);
  Focus.of(element).requestFocus();
  await _frames(tester);
  expect(Focus.of(element).hasFocus, isTrue);
}

Future<Library> _libraryFor(
  Directory directory,
  _FollowingScreen screen,
) async {
  final library = Library(File('${directory.path}/library.json'));
  if (screen != _FollowingScreen.empty) {
    await library.setFollowing('hg-100', true);
  }
  if (screen == _FollowingScreen.loading ||
      screen == _FollowingScreen.cachedFailure ||
      screen == _FollowingScreen.badge) {
    final cache = library.hongguoCacheFile!;
    await cache.parent.create(recursive: true);
    await cache.writeAsString(
      jsonEncode({
        'version': 1,
        'boards': <String, Object>{},
        'remembered': [_cacheCard],
        'followingUpdates': [
          {
            'id': 'hg-100',
            'episodeNumbers': [1, 2, 3],
            'seenThrough': 1,
            'checkedAt': _checkedAt.millisecondsSinceEpoch,
          },
        ],
      }),
      flush: true,
    );
  }
  return library;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  setUpAll(loadVisualTestFonts);

  for (final size in _sizes) {
    for (final screen in _FollowingScreen.values) {
      final name =
          'following${screen.name}_${size.width.toInt()}x${size.height.toInt()}';
      testWidgets('visual $name', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        final oldHighlight = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        final oldClient = debugNetworkImageHttpClientProvider;
        final posters = VisualPosterClient({
          Uri.parse(_posterUrl): File('assets/posters/tide.jpg')
              .readAsBytesSync(),
        });
        debugNetworkImageHttpClientProvider = () => posters;
        final directory = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('xingyu-follow-visual-'),
        ))!;
        final storage = (await tester.runAsync(
          () => _libraryFor(directory, screen),
        ))!;
        if (screen != _FollowingScreen.empty) {
          expect(storage.following, contains('hg-100'));
        }
        final source = _FollowingSource(screen);
        final feed = HongguoFeed(
          source,
          storage,
          persist: false,
          now: () => _checkedAt,
        );
        await tester.runAsync(feed.start);
        if (screen != _FollowingScreen.empty) {
          await tester.runAsync(() async {
            unawaited(feed.refreshFollowingUpdates());
            await Future<void>.delayed(Duration.zero);
          });
          await tester.runAsync(() => source.detailStarted.future);
          if (screen != _FollowingScreen.loading) {
            await tester.runAsync(() => source.detailFinished.future);
          }
        }
        final library = (await tester.runAsync(
          () => Library.temporary(source: storage),
        ))!;
        var decoderAttempts = 0;
        PlaybackBackend unavailable(Object _) {
          decoderAttempts++;
          throw StateError('Golden tests must not create a native decoder');
        }

        final player = Playback(
          library,
          catalog,
          factory: unavailable,
          networkFactory: unavailable,
          hongguo: source,
        );
        addTearDown(() async {
          try {
            await tester.pumpWidget(const SizedBox.shrink());
            if (!source.pending.isCompleted) source.pending.complete('done');
            await tester.pump();
            await tester.runAsync(() async {
              await player.close();
              await library.flush();
              storage.dispose();
              await directory.delete(recursive: true);
            });
          } finally {
            imageCache.clear();
            imageCache.clearLiveImages();
            debugNetworkImageHttpClientProvider = oldClient;
            FocusManager.instance.highlightStrategy = oldHighlight;
            tester.platformDispatcher.clearTextScaleFactorTestValue();
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          }
        });

        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('visual-follow-capture'),
            child: Theater(
              home: Lounge(
                catalog: catalog,
                library: library,
                html: '',
                player: player,
                feed: feed,
                enableHongguo: true,
                hongguo: source,
                source: BlenderSource(
                  fetch: (_) async =>
                      throw StateError('Unexpected online catalog request'),
                ),
              ),
            ),
          ),
        );
        await _frames(tester);
        await tester.tap(find.text('追剧').first);
        await tester.pump();
        await _frames(tester);

        switch (screen) {
          case _FollowingScreen.empty:
            expect(find.text('还没有追剧，在详情中选择「加入追剧」'), findsOneWidget);
          case _FollowingScreen.loading:
            expect(
              find.byKey(const ValueKey('refreshFollowingUpdates')),
              findsOneWidget,
            );
            expect(find.text('正在核验 · 保留缓存'), findsOneWidget);
            expect(find.text('上次成功 2026-12-30 09:07'), findsOneWidget);
          case _FollowingScreen.cachedFailure:
            expect(find.text('1 部剧暂时无法刷新，已保留上次结果'), findsOneWidget);
            expect(
              find.byKey(const ValueKey('retryFollowingUpdates')),
              findsOneWidget,
            );
            expect(find.text('更新 2 集'), findsOneWidget);
            expect(find.text('刷新失败 · 使用缓存'), findsOneWidget);
            expect(find.text('上次成功 2026-12-30 09:07'), findsOneWidget);
            await _focus(
              tester,
              find.byKey(const ValueKey('retryFollowingUpdates')),
            );
          case _FollowingScreen.coldFailure:
            expect(find.text('1 部剧暂时无法获取更新，可重试'), findsOneWidget);
            expect(
              find.byKey(const ValueKey('retryFollowingUpdates')),
              findsOneWidget,
            );
            expect(find.text('核验失败 · 暂无成功结果'), findsOneWidget);
            expect(find.text('2026-12-30 09:07'), findsNothing);
            await _focus(
              tester,
              find.byKey(const ValueKey('retryFollowingUpdates')),
            );
          case _FollowingScreen.badge:
            expect(find.text('发现 2 集已公开的新分集'), findsOneWidget);
            expect(find.text('更新 2 集'), findsOneWidget);
            expect(find.text('最近成功核验'), findsOneWidget);
            expect(find.text('2026-12-30 09:07'), findsOneWidget);
            await _focus(
              tester,
              find.byKey(const ValueKey('refreshFollowingUpdates')),
            );
        }
        await expectDecodedVisualImages(
          tester,
          requireImage:
              screen == _FollowingScreen.loading ||
              screen == _FollowingScreen.badge ||
              screen == _FollowingScreen.cachedFailure,
        );
        expect(decoderAttempts, 0);
        expect(posters.unexpected, isEmpty);
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byKey(const ValueKey('visual-follow-capture'))),
          size,
        );
        await expectLater(
          find.byKey(const ValueKey('visual-follow-capture')),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }
  }
}
