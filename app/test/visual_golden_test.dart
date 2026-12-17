import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_panel.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';

import 'support/visual_test_support.dart';

const _capture = ValueKey('visual-capture');
const _sizes = [Size(1264, 681), Size(1280, 720), Size(750, 404)];

enum _Screen {
  localHome,
  hongguoHome,
  hongguoLoading,
  hongguoFailure,
  localDetails,
  hongguoDetails,
  hongguoNoPreview;

  bool get online => this != localHome && this != localDetails;
  bool get detail =>
      this == localDetails || this == hongguoDetails || this == hongguoNoPreview;
}

Uri _poster(int index) =>
    Uri.https('p3-novel.byteimg.com', '/novel-pic/visual-fixture-$index.jpg');

class _VisualSource extends HongguoSource {
  _VisualSource(this.catalog, this.screen);

  final Catalog catalog;
  final _Screen screen;
  final pending = Completer<List<HongguoCard>>();
  final ranks = <String>[];
  final details = <String>[];
  final previews = <String>[];

  List<HongguoCard> get cards => [
    for (var i = 0; i < 6; i++)
      HongguoCard(
        id: '${100 + i}',
        title: catalog.items[i].title,
        posterUrl: _poster(i),
      ),
  ];

  @override
  Future<List<HongguoCard>> rank(String slug) async {
    ranks.add(slug);
    return switch (screen) {
      _Screen.hongguoLoading => pending.future,
      _Screen.hongguoFailure => throw const SocketException('fixture offline'),
      _ => cards,
    };
  }

  @override
  Future<Drama> detail(String seriesId) async {
    details.add(seriesId);
    final i = int.parse(seriesId) - 100;
    final local = catalog.items[i];
    return Drama.online(
      id: 'hg-$seriesId',
      title: local.title,
      genre: '都市短剧 · 全 79 集',
      pinyin: 'hong guo visual',
      summary: local.summary,
      posterUrl: _poster(i),
      episodes: [
        for (var episode = 1; episode <= 3; episode++)
          Episode.online(
            id: 'hg-$seriesId-$episode',
            title: '第 $episode 集',
            remoteId: seriesId,
            sourceUrl: Uri.https(
              'hongguoduanju.com',
              '/player/$seriesId/$episode',
            ),
          ),
      ],
    );
  }

  @override
  Future<Uri> resolve(Episode episode) async {
    previews.add(episode.id);
    if (screen == _Screen.hongguoNoPreview) throw const HongguoNoPreview();
    return Uri.https('hongguoduanju.com', '/video/public/v1_fixture/360p.mp4');
  }
}

Finder _key(String value) => find.byKey(ValueKey(value));

/// Uses a fixed frame schedule, including for the indeterminate loading state.
Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 6; frame++) {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  setUpAll(loadVisualTestFonts);

  for (final size in _sizes) {
    for (final screen in _Screen.values) {
      final name = '${screen.name}_${size.width.toInt()}x${size.height.toInt()}';
      testWidgets('visual $name', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        final oldHighlight = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        final oldClient = debugNetworkImageHttpClientProvider;
        final posters = VisualPosterClient({
          for (var i = 0; i < 6; i++)
            _poster(i): File(
              'assets/posters/${catalog.items[i].id}.jpg',
            ).readAsBytesSync(),
        });
        debugNetworkImageHttpClientProvider = () => posters;
        final source = _VisualSource(catalog, screen);
        final library = await Library.temporary();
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
            if (!source.pending.isCompleted) source.pending.complete([]);
            await tester.pump();
            await player.close();
            await library.flush();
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
            key: _capture,
            child: Theater(
              home: Lounge(
                catalog: catalog,
                library: library,
                html: '',
                player: player,
                enableHongguo: screen.online,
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
        // Load the home images before navigation as a user sees the full page.
        await expectDecodedVisualImages(
          tester,
          requireImage: screen != _Screen.hongguoLoading,
        );

        if (screen.detail) {
          final target = _key(
            screen == _Screen.localDetails ? 'tide' : 'hg-100',
          );
          expect(target, findsOneWidget);
          await tester.ensureVisible(target);
          await tester.tap(target);
          await _frames(tester);
          await expectDecodedVisualImages(tester);
          if (screen == _Screen.localDetails) {
            final back = find.text('返回片库');
            expect(back, findsOneWidget);
            await tester.ensureVisible(back);
            Focus.of(tester.element(back)).requestFocus();
            await _frames(tester);
            expect(Focus.of(tester.element(back)).hasFocus, isTrue);
            expect(_key('tide-1'), findsOneWidget);
          } else {
            final state = tester.state<HongguoDetailsState>(
              find.byType(HongguoDetails),
            );
            expect(state.loading, isFalse);
            expect(source.details, ['100']);
            expect(source.previews, ['hg-100-1']);
            expect(_key('hgOfficial'), findsOneWidget);
            if (screen == _Screen.hongguoDetails) {
              expect(state.lookupError, isNull);
              expect(_key('hgPreview'), findsOneWidget);
              expect(find.text('其余分集请前往红果官网观看。'), findsOneWidget);
              await _focus(tester, _key('hgPreview'));
            } else {
              expect(state.lookupError, isA<HongguoNoPreview>());
              expect(_key('hgPreview'), findsNothing);
              expect(
                find.text('暂无首集试看，请前往红果官网详情。'),
                findsOneWidget,
              );
              await _focus(tester, _key('hgOfficial'));
            }
          }
        } else {
          switch (screen) {
            case _Screen.localHome:
              expect(_key('tide'), findsOneWidget);
              expect(_key('spotlight-play'), findsOneWidget);
            case _Screen.hongguoHome:
              expect(_key('hg-100'), findsOneWidget);
              expect(_key('hg-105'), findsOneWidget);
              expect(_key('tide'), findsNothing);
              expect(_key('spotlight-play'), findsNothing);
            case _Screen.hongguoLoading:
              expect(_key('hongguoLoading'), findsOneWidget);
              expect(find.byType(CircularProgressIndicator), findsOneWidget);
              expect(_key('hg-100'), findsNothing);
              expect(_key('tide'), findsNothing);
            case _Screen.hongguoFailure:
              expect(_key('hongguoStatus'), findsOneWidget);
              expect(_key('retryHongguo'), findsOneWidget);
              expect(find.textContaining('红果榜单暂时不可用'), findsOneWidget);
              expect(_key('tide'), findsOneWidget);
            default:
              fail('Detail screens must use the detail assertions');
          }
          await _focus(
            tester,
            _key(
              screen == _Screen.hongguoLoading
                  ? 'toggleLocal'
                  : 'spotlight-detail',
            ),
          );
        }

        expect(source.ranks, screen.online ? ['hot-drama'] : isEmpty);
        if (!screen.detail) {
          expect(source.details, isEmpty);
          expect(source.previews, isEmpty);
        }
        expect(decoderAttempts, 0);
        expect(player.episode, isNull);
        expect(posters.unexpected, isEmpty);
        if (screen == _Screen.hongguoHome) {
          expect(posters.requested.toSet(), containsAll(posters.posters.keys));
        } else if (screen == _Screen.hongguoDetails ||
            screen == _Screen.hongguoNoPreview) {
          expect(posters.requested.toSet(), contains(_poster(0)));
        } else {
          expect(posters.requested, isEmpty);
        }
        final context = tester.element(find.byType(Lounge));
        expect(MediaQuery.textScalerOf(context).scale(16), 16);
        expect(MediaQuery.devicePixelRatioOf(context), 1);
        expect(tester.getSize(find.byKey(_capture)), size);
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(_capture),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }
  }
}
