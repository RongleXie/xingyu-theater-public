import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_panel.dart';
import 'package:xingyu/main.dart';

class _Source implements HongguoSource {
  final requests = <String>[];
  final ranks = <Completer<List<HongguoCard>>>[];
  final details = <Completer<Drama>>[];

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
  Future<Uri> resolve(Episode episode) => throw StateError('unexpected lookup');
}

void main() {
  final cards = [
    HongguoCard(id: '123', title: '星河'),
    HongguoCard(id: '456', title: '长夜'),
  ];
  Drama show({int start = 1}) => Drama.online(
    id: 'hg-123',
    title: '星河',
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
  late GlobalKey<HongguoPanelState> key;
  late List<String> previews;
  Future<void> boot(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    source = _Source();
    key = GlobalKey<HongguoPanelState>();
    previews = [];
    await t.pumpWidget(
      Theater(
        home: Scaffold(
          body: HongguoPanel(
            key: key,
            source: source,
            onBack: () {},
            onPreview: (d, e) => previews.add(e.id),
          ),
        ),
      ),
    );
    expect(source.requests, ['hot-real-drama']);
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.pump();
    await t.tap(target);
    await t.pump();
  }

  final first = find.byKey(const ValueKey('hgCard-0'));
  final preview = find.byKey(const ValueKey('hgPreview'));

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
