import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_feed.dart';
import 'package:xingyu/hongguo_panel.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/media.dart';

class _Source implements HongguoSource {
  final requests = <String>[];
  final ranks = <Completer<List<HongguoCard>>>[];
  final details = <Completer<Drama>>[];
  final lookups = <String>[];
  Completer<Uri>? checking;
  String? planEpisodeId;

  @override
  Future<List<HongguoCard>> rank(String slug) {
    requests.add(slug);
    ranks.add(Completer());
    return ranks.last.future;
  }

  @override
  Future<Drama> detail(String seriesId) {
    requests.add(seriesId);
    details.add(Completer());
    return details.last.future;
  }

  @override
  Future<Uri> resolve(Episode episode) async {
    lookups.add(episode.id);
    if (checking != null) return checking!.future;
    return Uri.https('hongguoduanju.com', '/video/public/v1_first/360p.mp4');
  }

  @override
  Future<MediaPlan> resolvePlan(Episode episode) async => MediaPlan(
    episodeId: planEpisodeId ?? episode.id,
    url: await resolve(episode),
    lineId: 'preview-360p',
    quality: 360,
  );
}

void main() {
  final cards = [
    HongguoCard(id: '123', title: '星河'),
    HongguoCard(id: '456', title: '长夜'),
  ];
  Drama show({int start = 1, String title = '星河'}) => Drama.online(
    id: 'hg-123',
    title: title,
    genre: '奇幻',
    pinyin: 'xing he',
    summary: '全 79 集',
    episodes: [
      for (var i = start; i <= 3; i++)
        Episode.online(
          id: 'hg-123-$i',
          title: '第 $i 集',
          remoteId: '123',
          sourceUrl: Uri.https('hongguoduanju.com', '/player/123/$i'),
        ),
    ],
  );
  late _Source source;
  late Library library;
  late HongguoFeed feed;
  late GlobalKey<HongguoPanelState> key;
  late List<String> previews;
  late List<String> previewPlans;
  late List<String> restartPlans;
  late ValueNotifier<bool> active;
  Future<void> boot(
    WidgetTester t,
    Size size, {
    String? savedRank,
    String? savedQuery,
    bool savedAllRanks = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    source = _Source();
    library = await Library.temporary();
    if (savedRank != null || savedQuery != null || savedAllRanks) {
      await library.savePreferences(
        hongguoRank: savedRank,
        hongguoQuery: savedQuery,
        hongguoAllRanks: savedAllRanks,
      );
    }
    feed = HongguoFeed(source, library);
    addTearDown(library.dispose);
    addTearDown(feed.dispose);
    key = GlobalKey<HongguoPanelState>();
    previews = [];
    previewPlans = [];
    restartPlans = [];
    active = ValueNotifier(true);
    addTearDown(active.dispose);
    await t.pumpWidget(
      Theater(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (_, visible, _) => ExcludeFocus(
              excluding: !visible,
              child: HongguoPanel(
                key: key,
                source: source,
                library: library,
                feed: feed,
                active: visible,
                onBack: () {},
                onPreview: (d, e) => previews.add(e.id),
                onPreviewWithPlan: (d, e, plan) {
                  previews.add(e.id);
                  previewPlans.add([e.id, plan?.episodeId ?? ''].join(':'));
                },
                onRestartPreview: (d, e, plan) =>
                    restartPlans.add([e.id, plan?.episodeId ?? ''].join(':')),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    expect(
      source.requests,
      savedAllRanks
          ? ['hot-real-drama', 'hot-drama', 'hot-comic-drama']
          : [savedRank ?? 'hot-real-drama'],
    );
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.pump();
    await t.tap(target);
    await t.pump();
  }

  final first = find.byKey(const ValueKey('hgCard-0'));
  final preview = find.byKey(const ValueKey('hgPreview'));
  final restart = find.byKey(const ValueKey('hgRestartPreview'));
  final direct = find.byKey(const ValueKey('hgDirect'));
  final input = find.byKey(const ValueKey('hgDirectInput'));
  final submit = find.byKey(const ValueKey('hgDirectSubmit'));
  final official = find.byKey(const ValueKey('hgOfficial'));
  final search = find.byKey(const ValueKey('hgSearch'));
  final refresh = find.byKey(const ValueKey('hgRefresh'));

  testWidgets('restores saved Hongguo rank and query', (t) async {
    await boot(
      t,
      const Size(640, 360),
      savedRank: 'new-drama',
      savedQuery: '星',
    );
    expect(source.requests, ['new-drama']);
    expect(t.widget<TextField>(search).controller!.text, '星');
  });

  testWidgets('restores combined ranking search mode', (t) async {
    await boot(t, const Size(640, 360), savedAllRanks: true);
    expect(source.requests, ['hot-real-drama', 'hot-drama', 'hot-comic-drama']);
  });

  testWidgets('persists Hongguo query and combined mode', (t) async {
    await boot(t, const Size(640, 360));
    source.ranks.single.complete(cards);
    await t.pumpAndSettle();
    await t.enterText(search, '长夜');
    await t.pump(const Duration(milliseconds: 301));
    await library.flush();
    expect(library.preferences.hongguoQuery, '长夜');

    await tap(t, find.byKey(const ValueKey('hgAllRanks')));
    await library.flush();
    expect(library.preferences.hongguoAllRanks, isTrue);
  });

  testWidgets('refresh keeps the previous rank visible while retrying', (
    t,
  ) async {
    await boot(t, const Size(640, 360));
    source.ranks.single.complete(cards);
    await t.pumpAndSettle();
    await tap(t, refresh);
    expect(source.requests, ['hot-real-drama', 'hot-real-drama']);
    expect(find.text('星河'), findsOneWidget);
    source.ranks[1].completeError(TimeoutException('offline'));
    await t.pumpAndSettle();
    expect(find.text('星河'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('direct lookup works when all ranks time out', (t) async {
    await boot(t, const Size(640, 360));
    source.ranks.single.completeError(TimeoutException('timeout'));
    await t.pumpAndSettle();
    expect(find.textContaining('部分剧目可在应用内试看首集'), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('hgAllRanks')));
    for (var i = 1; i < hongguoRanks.length; i++) {
      source.ranks[i].completeError(TimeoutException('timeout'));
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.textContaining('所有榜单暂不可用'), findsOneWidget);
    expect(find.text('暂无剧目'), findsNothing);
    expect(find.text('重试'), findsOneWidget);
    await tap(t, direct);
    await t.pumpAndSettle();
    await t.enterText(input, '123');
    await tap(t, submit);
    await t.pump();
    expect(source.requests.last, '123');
    source.details.single.complete(show());
    await t.pumpAndSettle();
    await tap(t, preview);
    expect(previews, ['hg-123-1']);
    expect(previewPlans, ['hg-123-1:hg-123-1']);
    expect(official, findsOneWidget);
    expect(find.byKey(const ValueKey('hg-123-2')), findsOneWidget);
  });

  testWidgets('detail exposes stable loading and ready status semantics', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    try {
      await boot(t, const Size(640, 360));
      source.ranks.single.complete(cards);
      await t.pumpAndSettle();
      await tap(t, first);
      expect(find.byKey(const ValueKey('hgDetailLoading')), findsOneWidget);
      source.details.single.complete(show());
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hgDetailStatus')), findsOneWidget);
      expect(find.bySemanticsLabel('红果首集试看可用'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('official-only detail exposes its state and official entry', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    try {
      await boot(t, const Size(640, 360));
      source.ranks.single.complete(cards);
      await t.pumpAndSettle();
      await tap(t, first);
      source.details.single.complete(show(start: 2));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('红果详情仅支持前往官网观看'), findsOneWidget);
      expect(official, findsOneWidget);
      expect(preview, findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('detail lookup failure exposes semantic status and retry key', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    try {
      await boot(t, const Size(640, 360));
      source.ranks.single.complete(cards);
      await t.pumpAndSettle();
      await tap(t, first);
      source.details.single.completeError(const FormatException());
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('红果详情加载失败'), findsOneWidget);
      expect(find.byKey(const ValueKey('hgDetailRetryLookup')), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'search across ranks, keep successes and retry failed rank only',
    (t) async {
      await boot(t, const Size(1280, 720));
      source.ranks.single.complete(cards);
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('hgAllRanks')));
      for (var i = 1; i < hongguoRanks.length; i++) {
        final slug = source.requests[i];
        if (slug == 'followed-drama') {
          source.ranks[i].completeError(const FormatException());
        } else {
          source.ranks[i].complete([
            ...cards,
            if (slug == 'new-drama')
              for (var n = 1; n <= 27; n++)
                HongguoCard(id: '8$n', title: '新剧$n'),
          ]);
        }
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(find.text('星河'), findsOneWidget);
      expect(find.text('未加载 · 收藏榜'), findsOneWidget);
      expect(find.text('新剧27'), findsNothing);
      await tap(t, find.text('加载更多'));
      expect(find.text('新剧27'), findsOneWidget);
      await t.enterText(search, '新剧27');
      await t.pumpAndSettle();
      expect(find.text('星河'), findsNothing);
      expect(source.requests.length, 8);
      await tap(t, find.text('重试'));
      expect(find.byKey(const ValueKey('hgCard-28')), findsOneWidget);
      expect(source.requests.last, 'followed-drama');
      source.ranks.last.complete(cards);
      await t.pumpAndSettle();
      expect(source.requests.length, 9);
      expect(find.text('未加载 · 收藏榜'), findsNothing);
      expect(find.byKey(const ValueKey('hgCard-28')), findsOneWidget);
      expect(find.text('星河'), findsNothing);
    },
  );

  for (final inserted in [1, 25]) {
    testWidgets('restore the same card after $inserted earlier entries', (
      t,
    ) async {
      await boot(t, const Size(640, 360));
      source.ranks.single.completeError(TimeoutException('timeout'));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('hgAllRanks')));
      for (var i = 1; i < hongguoRanks.length; i++) {
        source.ranks[i].complete(i == 1 ? cards : []);
        await t.pump();
      }
      await t.pumpAndSettle();
      await tap(t, find.text('重试'));
      expect(source.requests, [...hongguoRanks.keys, 'hot-real-drama']);
      await tap(t, first);
      source.details.single.complete(show());
      source.ranks.last.complete([
        for (var i = 0; i < inserted; i++)
          HongguoCard(id: '9$i', title: '新排名$i'),
      ]);
      await t.pumpAndSettle();
      await tap(t, find.text('返回榜单'));
      await t.pumpAndSettle();
      final original = find.byKey(ValueKey('hgCard-$inserted'));
      expect(t.widget<TextButton>(original).focusNode!.hasFocus, isTrue);
      expect(original.hitTestable(), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(source.requests.last, '123');
      expect(source.details, hasLength(2));
      source.details.last.complete(show());
      await t.pumpAndSettle();
    });
  }

  testWidgets('removed card returns focus to direct lookup', (t) async {
    await boot(t, const Size(640, 360));
    source.ranks.single.complete(cards);
    await t.pumpAndSettle();
    await tap(t, first);
    source.details.single.complete(show());
    await t.pumpAndSettle();
    final refresh = feed.load('hot-real-drama', refresh: true);
    await t.pump();
    source.ranks.last.complete([cards.last]);
    await refresh;
    await t.pumpAndSettle();
    await tap(t, find.text('返回榜单'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('星河'), findsNothing);
    expect(find.text('长夜'), findsOneWidget);
    expect(t.widget<TextButton>(direct).focusNode!.hasFocus, isTrue);
    expect(direct.hitTestable(), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(input, findsOneWidget);
  });

  testWidgets('no preview button until a public address is verified', (
    t,
  ) async {
    await boot(t, const Size(640, 360));
    await library.saveProgress('hg-123-1', 11);
    source.ranks.single.complete(cards);
    await t.pumpAndSettle();
    await tap(t, first);
    source.checking = Completer<Uri>();
    source.details.single.complete(show());
    await t.pump();
    await t.pump();
    expect(source.lookups, ['hg-123-1']);
    expect(preview, findsNothing);
    expect(restart, findsNothing);
    expect(official, findsOneWidget);
    source.checking!.completeError(const HongguoNoPreview());
    await t.pumpAndSettle();
    expect(preview, findsNothing);
    expect(restart, findsNothing);
    expect(official, findsOneWidget);
    expect(find.textContaining('暂无首集试看'), findsOneWidget);
    expect(find.byKey(const ValueKey('hg-123-2')), findsOneWidget);
    expect(previews, isEmpty);
  });

  for (final size in const [Size(750, 404), Size(1264, 681), Size(1280, 720)]) {
    testWidgets(
      'preview follows the verified checkpoint and restores focus $size',
      (t) async {
        await boot(t, size);
        await library.saveProgress('hg-456-1', 11);
        await library.saveProgress('hg-123-2', 35);
        source.ranks.single.complete(cards);
        await t.pumpAndSettle();
        await tap(t, first);
        source.details.single.complete(show(title: '星河长夜之穿过万千世界与你在群星尽头重逢的那一天'));
        await t.pumpAndSettle();
        expect(find.text('首集试看'), findsOneWidget);
        expect(restart, findsNothing);

        await library.saveProgress('hg-123-1', 11);
        await t.pumpAndSettle();
        expect(find.text('继续试看 00:11'), findsOneWidget);
        expect(find.text('从头试看'), findsOneWidget);
        await tap(t, preview);
        expect(previewPlans, ['hg-123-1:hg-123-1']);
        expect(restartPlans, isEmpty);
        active.value = false;
        await t.pump();
        await library.saveProgress('hg-123-1', 75);
        active.value = true;
        await t.pumpAndSettle();
        expect(find.text('继续试看 01:15'), findsOneWidget);
        expect(t.widget<FilledButton>(preview).focusNode!.hasFocus, isTrue);

        await t.ensureVisible(restart);
        t.widget<OutlinedButton>(restart).focusNode!.requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pump();
        expect(previews, ['hg-123-1']);
        expect(restartPlans, ['hg-123-1:']);
        expect(library.progress['hg-123-1'], 75);
        // On failed initialization the original checkpoint and button survive.
        active.value = false;
        await t.pump();
        active.value = true;
        await t.pumpAndSettle();
        expect(t.widget<OutlinedButton>(restart).focusNode!.hasFocus, isTrue);
        expect(find.text('继续试看 01:15'), findsOneWidget);

        await tap(t, restart);
        active.value = false;
        await t.pump();
        await library.saveProgress('hg-123-1', 0);
        await t.pump();
        active.value = true;
        await t.pumpAndSettle();
        expect(restart, findsNothing);
        expect(find.text('首集试看'), findsOneWidget);
        expect(t.widget<FilledButton>(preview).focusNode!.hasFocus, isTrue);
        expect(preview.hitTestable(), findsOneWidget);
        expect(source.lookups, ['hg-123-1']);
        expect(official, findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('reject a mismatched plan before allowing a verified restart', (
    t,
  ) async {
    await boot(t, const Size(750, 404));
    await library.saveProgress('hg-123-1', 11);
    source.ranks.single.complete(cards);
    await t.pumpAndSettle();
    await tap(t, first);
    source.planEpisodeId = 'hg-456-1';
    source.details.single.complete(show());
    await t.pumpAndSettle();
    expect(preview, findsNothing);
    expect(restart, findsNothing);
    expect(official, findsOneWidget);
    source.planEpisodeId = null;
    await tap(t, find.byKey(const ValueKey('hgDetailRetryPreview')));
    source.details.last.complete(show());
    await t.pumpAndSettle();
    await tap(t, restart);
    expect(restartPlans, ['hg-123-1:hg-123-1']);
    expect(previews, isEmpty);
    expect(library.progress['hg-123-1'], 11);
  });

  testWidgets('switching profiles discards old progress and preview actions', (
    t,
  ) async {
    await boot(t, const Size(750, 404));
    await library.saveProgress('hg-123-1', 11);
    source.ranks.single.complete(cards);
    await t.pumpAndSettle();
    await tap(t, first);
    final cached = show();
    source.details.single.complete(cached);
    await t.pumpAndSettle();
    final oldRestart = t.widget<OutlinedButton>(restart).onPressed!;
    final previous = library;
    active.value = false;
    await t.pump();
    library = await Library.temporary();
    feed = HongguoFeed(source, library);
    addTearDown(library.dispose);
    addTearDown(feed.dispose);
    active.value = true;
    await t.pump();
    expect(preview, findsNothing);
    expect(restart, findsNothing);
    source.details.last.complete(cached);
    await t.pumpAndSettle();
    await previous.saveProgress('hg-123-1', 88);
    await t.pumpAndSettle();
    expect(find.text('首集试看'), findsOneWidget);
    expect(restart, findsNothing);
    oldRestart();
    expect(restartPlans, isEmpty);
    await tap(t, preview);
    expect(previewPlans, ['hg-123-1:hg-123-1']);
  });

  testWidgets(
    'reject invalid input, show a verified off-list title with no episodes',
    (t) async {
      await boot(t, const Size(640, 360));
      source.ranks.single.complete(cards);
      await t.pumpAndSettle();
      await t.enterText(search, '星');
      await tap(t, direct);
      await t.pumpAndSettle();
      await t.enterText(input, 'https://example.org/detail?series_id=789');
      await tap(t, submit);
      await t.pumpAndSettle();
      expect(find.text('请输入数字剧号或红果官网详情链接'), findsOneWidget);
      expect(source.details, isEmpty);
      await t.enterText(
        input,
        'https://hongguoduanju.com/detail?series_id=789',
      );
      await t.pumpAndSettle();
      await tap(t, submit);
      await t.pump();
      expect(source.requests.last, '789');
      source.details.single.completeError(
        const HongguoNoEpisodes(title: '榜外剧', summary: '全剧 30 集 · 官网列出 0 集'),
      );
      await t.pumpAndSettle();
      expect(find.text('榜外剧'), findsOneWidget);
      expect(find.text('全剧 30 集 · 官网列出 0 集'), findsOneWidget);
      expect(find.text('官网暂未列出可用分集'), findsOneWidget);
      expect(feed.find('789')?.title, '榜外剧');
      await tap(t, find.byKey(const ValueKey('hgFavorite')));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('hgFollow')));
      await t.pumpAndSettle();
      expect(library.favorites, contains('hg-789'));
      expect(library.following, contains('hg-789'));
      expect(find.text('已追剧'), findsOneWidget);
      expect(find.text('已收藏'), findsOneWidget);
      expect(source.lookups, isEmpty);
      expect(official, findsOneWidget);
      expect(preview, findsNothing);
      expect(key.currentState!.goBack(), isTrue);
      await t.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(find.text('长夜'), findsNothing);
      expect(t.widget<TextButton>(direct).focusNode!.hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await t.enterText(input, '123');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(source.requests.last, '123');
      source.details.last.complete(show());
      await t.pumpAndSettle();
      expect(preview, findsOneWidget);
      expect(official, findsOneWidget);
      expect(previews, isEmpty);
    },
  );

  testWidgets(
    'rank filtering, detail retry and preview preserve the query on back',
    (t) async {
      await boot(t, const Size(1280, 720));
      source.ranks.single.complete(cards);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '星');
      await t.pumpAndSettle();
      expect(find.text('长夜'), findsNothing);
      await tap(t, first);
      expect(source.requests.last, '123');
      source.details.single.completeError(const FormatException());
      await t.pumpAndSettle();
      await tap(t, find.text('重试'));
      source.details.last.complete(show());
      await t.pumpAndSettle();
      expect(find.text('全 79 集'), findsOneWidget);
      expect(find.byKey(const ValueKey('hg-123-3')), findsOneWidget);
      await tap(t, preview);
      expect(previews, ['hg-123-1']);
      expect(key.currentState!.goBack(), isTrue);
      await t.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(find.text('长夜'), findsNothing);
      expect(key.currentState!.goBack(), isFalse);
    },
  );

  testWidgets(
    'stale ranks and abandoned detail cannot override the current selection',
    (t) async {
      await boot(t, const Size(640, 360));
      await tap(t, find.text('漫剧热播榜'));
      expect(source.requests.last, 'hot-comic-drama');
      source.ranks.last.completeError(const FormatException());
      await t.pumpAndSettle();
      await tap(t, find.text('重试'));
      source.ranks.last.complete(cards);
      source.ranks.first.complete([]);
      await t.pumpAndSettle();
      await tap(t, first);
      expect(key.currentState!.goBack(), isTrue);
      await t.pumpAndSettle();
      await tap(t, first);
      source.details.last.complete(show(start: 2));
      source.details.first.complete(show());
      await t.pumpAndSettle();
      expect(preview, findsNothing);
      expect(find.byKey(const ValueKey('hg-123-2')), findsOneWidget);
      expect(previews, isEmpty);
    },
  );
}
