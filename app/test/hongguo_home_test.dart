import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_feed.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/remote.dart';

import 'support/test_decoder.dart';

const _hot = HongguoCard(id: '100', title: '潮汐之约');
const _new = HongguoCard(id: '200', title: '海边的旅馆');

class _Source extends HongguoSource {
  final requests = <String>[];
  final details = <String>[];
  final resolved = <String>[];
  List<int> episodeNumbers = [1];
  final episodesBySeries = <String, List<int>>{};
  final failedDetails = <String>{};
  final detailGates = <String, Completer<void>>{};
  Future<List<HongguoCard>> Function(String)? respond;

  @override
  Future<List<HongguoCard>> rank(String slug) async {
    requests.add(slug);
    if (respond != null) return respond!(slug);
    return slug == 'new-drama' ? [_new, _hot] : [_hot];
  }

  @override
  Future<Drama> detail(String seriesId) async {
    details.add(seriesId);
    if (detailGates[seriesId] case final gate?) await gate.future;
    if (failedDetails.contains(seriesId)) {
      throw const SocketException('offline');
    }
    return Drama.online(
      id: 'hg-$seriesId',
      title: '剧目 $seriesId',
      summary: '剧情介绍',
      genre: '短剧',
      pinyin: 'hong guo',
      episodes: [
        for (final number in episodesBySeries[seriesId] ?? episodeNumbers)
          Episode.online(
            id: 'hg-$seriesId-$number',
            title: '第$number集',
            remoteId: seriesId,
            sourceUrl: Uri.parse(
              number == 1
                  ? 'https://hongguoduanju.com/player/$seriesId'
                  : 'https://hongguoduanju.com/player/$seriesId/v1_$number',
            ),
            sourceId: 'hongguo',
          ),
      ],
      sourceId: 'hongguo',
    );
  }

  @override
  Future<Uri> resolve(Episode episode) async {
    resolved.add(episode.id);
    return Uri.parse('https://hongguoduanju.com/video/public/v1_test/360p.mp4');
  }
}

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  Finder byKey(String key) => find.byKey(ValueKey(key));

  Future<Playback> boot(
    WidgetTester t,
    _Source source, {
    Library? profile,
    bool localOnly = false,
    HongguoFeed? feed,
    PlaybackBackend Function(Uri)? networkFactory,
  }) async {
    final library = profile ?? await Library.temporary();
    PlaybackBackend unavailable(Uri _) =>
        throw StateError('test decoder unavailable');
    final player = Playback(
      library,
      catalog,
      hongguo: source,
      networkFactory: networkFactory ?? unavailable,
    );
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          enableHongguo: true,
          localOnly: localOnly,
          player: player,
          feed: feed,
          hongguo: source,
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    return player;
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> back(WidgetTester t) async {
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
  }

  void expectFollowingOrder(
    WidgetTester t,
    List<String> expected, {
    int? visible,
  }) {
    final dynamic state = t.state(find.byType(Lounge));
    expect(state.results, expected);
    final cards = t
        .widgetList<TextButton>(find.byType(TextButton))
        .map((button) => button.key)
        .whereType<ValueKey<String>>()
        .map((key) => key.value)
        .where(expected.contains)
        .toList();
    expect(cards, expected.take(visible ?? expected.length).toList());
  }

  testWidgets('the home hero loads only hot dramas and opens details first', (
    t,
  ) async {
    final source = _Source();
    final player = await boot(t, source);
    expect(source.requests, ['hot-drama']);
    expect(source.details, isEmpty);
    expect(source.resolved, isEmpty);
    expect(byKey('hg-100'), findsOneWidget);
    expect(byKey('tide'), findsNothing);
    expect(byKey('onlineOpen'), findsOneWidget);
    expect(byKey('hongguoOpen'), findsOneWidget);
    expect(byKey('spotlight-play'), findsNothing);
    await tap(t, byKey('spotlight-detail'));
    expect(source.details, ['100']);
    expect(source.resolved, ['hg-100-1']);
    expect(player.episode, isNull);
    await tap(t, byKey('hgPreview'));
    expect(player.episode?.id, 'hg-100-1');
    expect(find.text('重试'), findsOneWidget);
    await back(t);
    expect(byKey('hgPreview'), findsOneWidget);
    await back(t);
    expect(byKey('hg-100'), findsOneWidget);
    expect(source.details, ['100']);
  });

  testWidgets(
    'a local retry leaves only a profile-scoped failure in settings',
    (t) async {
      final source = _Source();
      var attempts = 0;
      final player = await boot(
        t,
        source,
        networkFactory: (_) {
          if (++attempts == 1) {
            throw StateError('private detail https://example.invalid/secret');
          }
          return TestDecoder();
        },
      );
      await tap(t, byKey('hg-100'));
      await tap(t, byKey('hgPreview'));
      await tap(t, byKey('retryPlayback'));
      expect(player.playing, isTrue);
      expect(source.resolved, ['hg-100-1', 'hg-100-1']);
      await back(t);
      await back(t);
      await tap(t, byKey('action-3'));
      await tap(t, find.text('诊断信息'));
      final report = t
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(report, contains('本会话首次失败'));
      expect(report, contains('红果首集 · failed · 打开片源'));
      expect(report, contains('最近尝试'));
      for (final secret in [
        'hg-100',
        '剧目 100',
        '潮汐之约',
        'private detail',
        'example.invalid',
        'https://',
      ]) {
        expect(report, isNot(contains(secret)));
      }
      await t.pumpWidget(const SizedBox.shrink());
      expect(player.lastFailureSummary, isNull);
      final other = await boot(t, source);
      expect(other.lastFailureSummary, isNull);
    },
  );

  for (final panel in [false, true]) {
    testWidgets(
      'preview resumes and restarts from the verified detail (panel=$panel)',
      (t) async {
        final source = _Source();
        final library = await Library.temporary();
        await library.saveProgress('hg-100-1', 11);
        var attempts = 0;
        final player = await boot(
          t,
          source,
          profile: library,
          networkFactory: (_) {
            if (++attempts == 2) throw StateError('cannot open');
            return TestDecoder();
          },
        );
        if (panel) await tap(t, byKey('hongguoOpen'));
        await tap(t, byKey(panel ? 'hgCard-0' : 'hg-100'));
        expect(find.text('继续试看 00:11'), findsOneWidget);
        await tap(t, byKey('hgPreview'));
        expect(player.position, 11);
        expect(source.resolved, ['hg-100-1']);
        await player.seek(16);
        await back(t);
        expect(find.text('继续试看 00:16'), findsOneWidget);
        await tap(t, byKey('hgRestartPreview'));
        expect(player.error, isNotNull);
        expect(library.progress['hg-100-1'], 16);
        await back(t);
        expect(find.text('继续试看 00:16'), findsOneWidget);
        expect(
          t
              .widget<OutlinedButton>(byKey('hgRestartPreview'))
              .focusNode!
              .hasFocus,
          isTrue,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(player.playing, isTrue);
        expect(player.position, 0);
        expect(source.resolved, List.filled(3, 'hg-100-1'));
        await back(t);
        expect(byKey('hgRestartPreview'), findsNothing);
        expect(
          t.widget<FilledButton>(byKey('hgPreview')).focusNode!.hasFocus,
          isTrue,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('cold Hongguo loading and failure expose stable visual states', (
    t,
  ) async {
    final source = _Source();
    final gate = Completer<List<HongguoCard>>();
    source.respond = (_) => gate.future;
    final library = await Library.temporary();
    final player = Playback(library, catalog, hongguo: source);
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          html: '',
          enableHongguo: true,
          player: player,
          hongguo: source,
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(byKey('hongguoLoading'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.completeError(const SocketException('offline'));
    await t.pumpAndSettle();
    expect(byKey('hongguoStatus'), findsOneWidget);
    expect(find.textContaining('红果榜单暂时不可用'), findsOneWidget);
    expect(byKey('retryHongguo'), findsOneWidget);
  });

  testWidgets('loading and retry states expose semantic status labels', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    try {
      final source = _Source();
      final gate = Completer<List<HongguoCard>>();
      source.respond = (_) => gate.future;
      final library = await Library.temporary();
      final player = Playback(library, catalog, hongguo: source);
      await t.pumpWidget(
        Theater(
          home: Lounge(
            catalog: catalog,
            library: library,
            html: '',
            enableHongguo: true,
            player: player,
            hongguo: source,
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel('正在加载红果综合热播榜'), findsOneWidget);
      gate.completeError(const SocketException('offline'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('红果榜单暂时不可用，已显示本地片库'), findsOneWidget);
      expect(byKey('retryHongguo'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
  testWidgets('phone retries and controls the same Hongguo preview', (t) async {
    final source = _Source();
    var attempts = 0;
    await boot(
      t,
      source,
      networkFactory: (_) {
        if (++attempts == 1) throw StateError('decoder unavailable');
        return TestDecoder();
      },
    );
    await tap(t, byKey('hg-100'));
    await tap(t, byKey('hgPreview'));
    final dynamic state = t.state(find.byType(Lounge));
    final remote = state.remote as RemoteServer;
    final failed = remote.snapshot();
    expect(failed['phase'], 'failed');
    expect(failed['episode'], 'hg-100-1');
    expect(failed['canRetry'], isTrue);
    expect(failed['preloading'], isFalse);
    expect(failed['selectedLine'], 'default');
    expect(failed['lineError'], isNull);
    final preview = (failed['items'] as List).first as Map;
    expect(preview['id'], 'hg-100');
    expect(preview['episodes'], [
      {'id': 'hg-100-1', 'title': '首集试看'},
    ]);
    final generation = failed['generation'] as int;
    await remote.command('retry', null, generation);
    await remote.command('retry', null, generation - 1);
    await t.pumpAndSettle();
    final playing = remote.snapshot();
    expect(attempts, 2);
    expect(playing['phase'], 'playing');
    expect(playing['episode'], 'hg-100-1');
    expect(playing['error'], isNull);
    expect(playing['generation'], greaterThan(generation));
    final current = playing['generation'] as int;
    await remote.command('pause', null, current);
    expect(remote.snapshot()['phase'], 'paused');
    await remote.command('play', null, current);
    expect(remote.snapshot()['phase'], 'playing');
    expect(remote.snapshot()['episode'], 'hg-100-1');
    expect(source.details, ['100']);
    expect(source.resolved, everyElement('hg-100-1'));
    await back(t);
    expect(byKey('hgPreview'), findsOneWidget);
  });

  testWidgets('a late home request cannot replace a local selection', (
    t,
  ) async {
    final pending = Completer<List<HongguoCard>>();
    final source = _Source()..respond = (_) => pending.future;
    final library = await Library.temporary();
    await boot(t, source, profile: library);
    expect(byKey('hongguoLoading'), findsOneWidget);
    await tap(t, byKey('toggleLocal'));
    expect(library.preferences.localOnly, isTrue);
    await tap(t, byKey('tide'));
    pending.complete([_hot]);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('返回片库'), findsOneWidget);
    await back(t);
    expect(byKey('hg-100'), findsNothing);
    expect(byKey('tide'), findsOneWidget);
    await tap(t, byKey('action-2'));
    expect(source.requests, ['hot-drama']);
    await back(t);
    await tap(t, byKey('toggleLocal'));
    expect(source.requests, ['hot-drama', 'hot-drama']);
    expect(library.preferences.localOnly, isFalse);
    expect(byKey('hg-100'), findsOneWidget);
  });

  for (final forced in [false, true]) {
    testWidgets('local startup is silent and preserves preference ($forced)', (
      t,
    ) async {
      final library = await Library.temporary();
      if (!forced) await library.savePreferences(localOnly: true);
      final source = _Source();
      await boot(t, source, profile: library, localOnly: forced);
      expect(byKey('hongguoOpen'), findsNothing);
      expect(byKey('tide'), findsOneWidget);
      expect(byKey('toggleLocal'), forced ? findsNothing : findsOneWidget);
      await tap(t, find.text('新剧推荐').first);
      await tap(t, find.text('排行榜').first);
      await tap(t, byKey('action-2'));
      expect(source.requests, isEmpty);
      expect(library.preferences.localOnly, !forced);
    });
  }

  testWidgets('failure and empty rank fall back to local with retry', (
    t,
  ) async {
    final source = _Source();
    source.respond = (_) async => switch (source.requests.length) {
      1 => throw const SocketException('offline'),
      2 => [],
      _ => [_hot],
    };
    await boot(t, source);
    expect(find.textContaining('暂时不可用'), findsOneWidget);
    expect(byKey('tide'), findsOneWidget);
    await tap(t, byKey('retryHongguo'));
    expect(find.textContaining('暂无剧目'), findsOneWidget);
    expect(byKey('tide'), findsOneWidget);
    await tap(t, byKey('retryHongguo'));
    expect(byKey('hg-100'), findsOneWidget);
    expect(byKey('retryHongguo'), findsNothing);
    expect(source.requests, List.filled(3, 'hot-drama'));
  });

  testWidgets('new releases, rankings and search reuse successful ranks', (
    t,
  ) async {
    final source = _Source();
    source.respond = (slug) async {
      if (slug == 'must-watch-drama' &&
          source.requests.where((s) => s == slug).length == 1) {
        throw const SocketException('offline');
      }
      return slug == 'new-drama' ? [_new, _hot] : [_hot];
    };
    await boot(t, source);
    await tap(t, find.text('新剧推荐').first);
    expect(source.requests, ['hot-drama', 'new-drama']);
    expect(byKey('hg-200'), findsOneWidget);
    await tap(t, find.text('排行榜').first);
    for (final name in hongguoRanks.values) {
      expect(find.text(name), findsWidgets);
    }
    await tap(t, find.text('新剧榜'));
    expect(find.text('1   海边的旅馆'), findsOneWidget);
    await tap(t, byKey('action-2'));
    expect(source.requests, unorderedEquals(hongguoRanks.keys));
    expect(byKey('hg-100'), findsOneWidget);
    expect(byKey('hg-200'), findsOneWidget);
    await tap(t, byKey('retryHongguo'));
    expect(source.requests, hasLength(9));
    expect(source.requests.last, 'must-watch-drama');
    expect(byKey('retryHongguo'), findsNothing);
    await t.enterText(find.byType(TextField), '潮汐');
    await t.pumpAndSettle();
    expect(byKey('hg-100'), findsOneWidget);
    expect(byKey('hg-200'), findsNothing);
    expect(byKey('tide'), findsOneWidget);
    for (final query in ['300', hongguoDetailUri('300').toString()]) {
      await t.enterText(find.byType(TextField), query);
      await t.pumpAndSettle();
      await tap(t, byKey('hg-300'));
      expect(source.details.last, '300');
      await back(t);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        query,
      );
      expect(t.widget<TextButton>(byKey('hg-300')).focusNode!.hasFocus, isTrue);
    }
  });

  testWidgets('late higher rank keeps search focus beyond the first page', (
    t,
  ) async {
    final first = Completer<List<HongguoCard>>();
    final source = _Source();
    source.respond = (slug) async {
      if (slug == 'hot-real-drama') return first.future;
      return [_hot];
    };
    await boot(t, source);
    await tap(t, byKey('action-2'));
    await t.enterText(find.byType(TextField), '潮汐');
    await t.pumpAndSettle();
    await tap(t, byKey('hg-100'));
    first.complete([
      for (int i = 1; i <= 30; i++) HongguoCard(id: '$i', title: '潮汐 $i'),
    ]);
    await t.pumpAndSettle();
    await back(t);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '潮汐');
    expect(t.widget<TextButton>(byKey('hg-100')).focusNode!.hasFocus, isTrue);
    expect(byKey('hg-100').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'returning from a reordered or removed Hongguo title focuses the current card',
    (t) async {
      final source = _Source();
      source.respond = (slug) async {
        if (slug != 'hot-drama') return const <HongguoCard>[];
        final attempt = source.requests.where((item) => item == slug).length;
        return switch (attempt) {
          1 => const [_hot, _new],
          2 => const [_new, _hot],
          _ => const [_new],
        };
      };
      await boot(t, source);
      await tap(t, byKey('hg-100'));
      final dynamic state = t.state(find.byType(Lounge));
      await state.feed.load('hot-drama', refresh: true);
      await t.pumpAndSettle();
      await back(t);
      expect(byKey('hg-100').hitTestable(), findsOneWidget);
      expect(t.widget<TextButton>(byKey('hg-100')).focusNode!.hasFocus, isTrue);

      await tap(t, byKey('hg-100'));
      await state.feed.load('hot-drama', refresh: true);
      await t.pumpAndSettle();
      expect(byKey('hg-100'), findsNothing);
      await back(t);
      expect(byKey('hg-200').hitTestable(), findsOneWidget);
      expect(t.widget<TextButton>(byKey('hg-200')).focusNode!.hasFocus, isTrue);
    },
  );

  testWidgets('existing local and Hongguo records survive a rank rotation', (
    t,
  ) async {
    final library = await Library.temporary();
    final local = catalog.items.first;
    await library.setFollowing(local.id, true);
    await library.setFavorite(local.id, true);
    await library.saveProgress(local.episodes.first.id, 12);
    await library.saveProgress('hg-300-1', 32);
    await library.setFavorite('hg-300', true);
    final source = _Source();
    await boot(t, source, profile: library);
    await tap(t, byKey('hg-100'));
    await tap(t, byKey('hgFollow'));
    await tap(t, byKey('hgFavorite'));
    await back(t);
    await tap(t, find.text('追剧'));
    expect(byKey(local.id), findsOneWidget);
    expect(byKey('hg-100'), findsOneWidget);
    await tap(t, byKey('action-1'));
    expect(byKey(local.id), findsOneWidget);
    expect(byKey('hg-100'), findsOneWidget);
    expect(byKey('hg-300'), findsOneWidget);
    await tap(t, find.text('最近观看'));
    expect(byKey(local.id), findsOneWidget);
    expect(find.text('续播 0:32'), findsOneWidget);
    await tap(t, byKey('hg-300'));
    expect(source.details.last, '300');
    await back(t);
    expect(t.widget<TextButton>(byKey('hg-300')).focusNode!.hasFocus, isTrue);
    expect(source.requests, ['hot-drama']);
  });

  testWidgets('home retains its six-column layout at TV and mobile widths', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final source = _Source();
    source.respond = (_) async => [
      for (var i = 1; i <= 6; i++)
        HongguoCard(id: '$i', title: '第$i部标题很长的红果短剧，标题长度超出横幅时截断'),
    ];
    await boot(t, source);
    for (final width in [1264.0, 750.0, 375.0]) {
      final scale = width / 1264;
      t.view.physicalSize = Size(width, 681 * scale);
      await t.pumpAndSettle();
      expect(t.getSize(byKey('spotlight')).height, closeTo(246 * scale, .1));
      for (var i = 0; i < 6; i++) {
        final tile = t.getRect(byKey('hg-${i + 1}'));
        expect(tile.left, closeTo((60.5 + 191.4 * i) * scale, .1));
        expect(tile.width, closeTo(160 * scale, .1));
      }
      expect(t.takeException(), isNull);
    }
  });

  for (final size in const [Size(750, 404), Size(1264, 681), Size(1280, 720)]) {
    testWidgets(
      'following filter keeps seen state, cached matches and focus at $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final source = _Source();
        final library = await Library.temporary();
        for (final id in ['hg-100', 'hg-200', 'hg-300']) {
          await library.setFollowing(id, true);
        }
        await boot(t, source, profile: library);
        await tap(t, find.text('追剧'));
        expect(source.details, hasLength(3));
        expect(find.text('检查完成，暂未发现新分集'), findsOneWidget);
        source.episodesBySeries.addAll({
          '100': [1, 2],
          '300': [1, 3, 4],
        });
        await tap(t, byKey('refreshFollowingUpdates'));
        expect(find.text('发现 3 集已公开的新分集'), findsOneWidget);
        await tap(t, byKey('followingUpdated'));
        expect(byKey('hg-100'), findsOneWidget);
        expect(byKey('hg-200'), findsNothing);
        expect(byKey('hg-300'), findsOneWidget);
        await tap(t, byKey('followingAll'));
        expect(byKey('hg-200'), findsOneWidget);
        await tap(t, byKey('followingUpdated'));
        expect(source.details, hasLength(6));
        expect(source.requests, ['hot-drama']);
        expect(source.resolved, isEmpty);

        source.failedDetails.add('100');
        await tap(t, byKey('refreshFollowingUpdates'));
        expect(find.textContaining('已保留上次结果'), findsOneWidget);
        expect(byKey('follow-update-hg-100'), findsOneWidget);
        expect(byKey('hg-200'), findsNothing);
        source.failedDetails.clear();
        await tap(t, byKey('retryFollowingUpdates'));
        expect(source.details, hasLength(10));
        expect(source.details.last, '100');
        await tap(t, byKey('hg-100'));
        await back(t);
        expect(byKey('hg-100'), findsNothing);
        expect(byKey('hg-200'), findsNothing);
        expect(
          t.widget<TextButton>(byKey('hg-300')).focusNode!.hasFocus,
          isTrue,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        await back(t);
        expect(byKey('hg-300'), findsNothing);
        expect(find.textContaining('选择「全部」'), findsOneWidget);
        expect(
          t.widget<TextButton>(byKey('followingAll')).focusNode!.hasFocus,
          isTrue,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        for (final id in library.following) {
          expect(byKey(id), findsOneWidget);
        }
        expect(source.details, hasLength(12));
        expect(source.resolved, ['hg-100-1', 'hg-300-1']);
        await tap(t, byKey('followingUpdated'));
        await back(t);
        await tap(t, find.text('追剧'));
        expect(byKey('hg-200'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final size in const [Size(750, 404), Size(1264, 681), Size(1280, 720)]) {
    testWidgets(
      'following cards expose five check states and local dates at $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final semantics = t.ensureSemantics();
        try {
          final library = await Library.temporary();
          for (final id in ['hg-100', 'hg-200']) {
            await library.setFollowing(id, true);
          }
          final source = _Source()..failedDetails.add('200');
          var now = DateTime(2026, 12, 30, 9, 7);
          final feed = HongguoFeed(
            source,
            library,
            persist: false,
            now: () => now,
          );
          await boot(t, source, profile: library, feed: feed);
          await tap(t, find.text('追剧'));
          Finder status(String id, String text) => find.descendant(
            of: byKey('follow-status-$id'),
            matching: find.text(text),
          );
          String label(String id) =>
              t.widget<Semantics>(byKey('follow-status-$id')).properties.label!;
          expect(status('hg-100', '最近成功核验'), findsOneWidget);
          expect(status('hg-100', '2026-12-30 09:07'), findsOneWidget);
          expect(label('hg-100'), contains('2026年12月30日 9时07分'));
          expect(
            find.bySemanticsLabel(RegExp('2026年12月30日 9时07分')),
            findsOneWidget,
          );
          expect(status('hg-200', '核验失败 · 暂无成功结果'), findsOneWidget);
          expect(label('hg-200'), isNot(contains('上次成功')));
          expect(label('hg-200'), isNot(contains('没有更新')));
          expect(feed.followingUpdateBatchCount, 1);
          expect(source.details, hasLength(2));

          for (final id in ['100', '200']) {
            source.detailGates[id] = Completer<void>();
          }
          addTearDown(() {
            for (final gate in source.detailGates.values) {
              if (!gate.isCompleted) gate.complete();
            }
          });
          now = DateTime(2027, 1, 2, 18, 4);
          final refreshing = feed.refreshFollowingUpdates();
          // The restored future publishes loading after an asynchronous boundary.
          // Flush that notification before drawing its newly scheduled frame.
          await t.pump();
          expect(feed.followingUpdateLoading, {'hg-100', 'hg-200'});
          expect(
            feed.followingUpdates['hg-100']!.checkedAt,
            DateTime(2026, 12, 30, 9, 7).millisecondsSinceEpoch,
          );
          expect(source.details, hasLength(4));
          await t.pump();
          expect(status('hg-100', '正在核验 · 保留缓存'), findsOneWidget);
          expect(status('hg-100', '上次成功 2026-12-30 09:07'), findsOneWidget);
          expect(status('hg-200', '正在核验'), findsOneWidget);
          expect(label('hg-200'), isNot(contains('上次成功')));
          expect(feed.followingUpdateBatchCount, 1);
          source.failedDetails.add('100');
          for (final gate in source.detailGates.values) {
            gate.complete();
          }
          await refreshing;
          await t.pumpAndSettle();
          expect(status('hg-100', '刷新失败 · 使用缓存'), findsOneWidget);
          expect(status('hg-100', '上次成功 2026-12-30 09:07'), findsOneWidget);
          expect(find.text('2027-01-02 18:04'), findsNothing);
          expect(status('hg-200', '核验失败 · 暂无成功结果'), findsOneWidget);
          expect(feed.followingUpdateBatchCount, 2);

          await library.setFollowing('hg-300', true);
          final dynamic state = t.state(find.byType(Lounge));
          state.refresh(() {});
          await t.pumpAndSettle();
          expect(status('hg-300', '尚未核验'), findsOneWidget);
          expect(label('hg-300'), '尚未核验');
          t.widget<TextButton>(byKey('hg-300')).focusNode!.requestFocus();
          await t.pump();
          expect(
            t.widget<TextButton>(byKey('hg-300')).focusNode!.hasFocus,
            isTrue,
          );
          expect(source.details, hasLength(4));
          expect(source.requests, ['hot-drama']);
          expect(source.resolved, isEmpty);
          expect(feed.followingUpdateBatchCount, 2);
          expect(t.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'following sort waits for a whole batch and keeps read focus at $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final library = await Library.temporary();
        final local = catalog.items.first.id;
        final original = ['hg-300', 'hg-100', local, 'hg-200', 'hg-400'];
        for (final id in original) {
          await library.setFollowing(id, true);
        }
        final source = _Source();
        final feed = HongguoFeed(
          source,
          library,
          persist: false,
          now: () => DateTime(2026, 12, 30, 9, 7),
        );
        await feed.refreshFollowingUpdates();
        await boot(t, source, profile: library, feed: feed);
        await tap(t, find.text('追剧'));
        expectFollowingOrder(t, original);
        expect(source.details, hasLength(8));
        await tap(t, byKey('followingUpdatesFirst'));
        expectFollowingOrder(t, original);
        expect(source.details, hasLength(8));
        source.episodesBySeries.addAll({
          '100': [1, 2, 3],
          '200': [1, 3, 4],
          '300': [1, 2],
        });
        // No frame observes this batch's loading state. Its completion must
        // still update the one shared order on the next frame.
        await feed.refreshFollowingUpdates();
        expectFollowingOrder(t, original);
        await t.pumpAndSettle();
        final firstOrder = ['hg-100', 'hg-200', 'hg-300', local, 'hg-400'];
        expectFollowingOrder(t, firstOrder);
        expect(feed.followingUpdateBatchCount, 3);
        final beforeControls = Map<String, int>.fromEntries(
          feed.followingUpdates.entries.map(
            (entry) => MapEntry(entry.key, entry.value.seenThrough),
          ),
        );
        await tap(t, byKey('followingOriginalOrder'));
        expectFollowingOrder(t, original);
        await tap(t, byKey('followingUpdatesFirst'));
        expectFollowingOrder(t, firstOrder);
        expect(source.details, hasLength(12));
        expect(
          feed.followingUpdates.map(
            (id, update) => MapEntry(id, update.seenThrough),
          ),
          beforeControls,
        );

        for (final id in ['100', '200', '300', '400']) {
          source.detailGates[id] = Completer<void>();
        }
        addTearDown(() {
          for (final gate in source.detailGates.values) {
            if (!gate.isCompleted) gate.complete();
          }
        });
        source.episodesBySeries.addAll({
          '100': [1, 2],
          '300': [1, 2, 3, 4, 5, 6],
        });
        final refreshing = feed.refreshFollowingUpdates();
        await t.pump();
        expectFollowingOrder(t, firstOrder);
        source.detailGates['300']!.complete();
        await t.pump();
        expect(feed.followingUpdates['hg-300']!.newEpisodeCount, 5);
        expect(feed.followingUpdateLoading, isNotEmpty);
        expect(feed.followingUpdateBatchCount, 3);
        expectFollowingOrder(t, firstOrder);
        await tap(t, byKey('followingUpdated'));
        expectFollowingOrder(t, ['hg-100', 'hg-200', 'hg-300']);
        expect(source.details, hasLength(16));
        for (final id in ['100', '200', '400']) {
          source.detailGates[id]!.complete();
        }
        await refreshing;
        await t.pumpAndSettle();
        expectFollowingOrder(t, ['hg-300', 'hg-200', 'hg-100']);
        expect(feed.followingUpdateBatchCount, 4);
        await tap(t, byKey('followingAll'));
        final completedOrder = ['hg-300', 'hg-200', 'hg-100', local, 'hg-400'];
        expectFollowingOrder(t, completedOrder);
        await tap(t, byKey('hg-300'));
        await back(t);
        expectFollowingOrder(t, completedOrder);
        expect(feed.followingUpdates['hg-300']!.newEpisodeCount, 0);
        expect(
          t.widget<TextButton>(byKey('hg-300')).focusNode!.hasFocus,
          isTrue,
        );
        expect(feed.followingUpdateBatchCount, 4);
        expect(source.details, hasLength(17));
        await tap(t, byKey('followingUpdated'));
        expectFollowingOrder(t, ['hg-200', 'hg-100']);
        await tap(t, byKey('hg-200'));
        await back(t);
        expectFollowingOrder(t, ['hg-100']);
        expect(
          t.widget<TextButton>(byKey('hg-100')).focusNode!.hasFocus,
          isTrue,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        await back(t);
        expectFollowingOrder(t, []);
        expect(
          t.widget<TextButton>(byKey('followingAll')).focusNode!.hasFocus,
          isTrue,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expectFollowingOrder(t, completedOrder);
        expect(feed.followingUpdateBatchCount, 4);
        expect(source.details, hasLength(19));
        expect(source.resolved, ['hg-300-1', 'hg-200-1', 'hg-100-1']);
        expect(source.requests, ['hot-drama']);

        await library.setFollowing('hg-400', false);
        await library.setFollowing('hg-500', true);
        await feed.clearFollowingUpdate('hg-400');
        await t.pumpAndSettle();
        expectFollowingOrder(t, [
          'hg-300',
          'hg-200',
          'hg-100',
          local,
          'hg-500',
        ]);
        expect(source.details, hasLength(19));
        await back(t);
        await tap(t, find.text('追剧'));
        expectFollowingOrder(t, [
          'hg-300',
          'hg-100',
          local,
          'hg-200',
          'hg-500',
        ]);
        final dynamic state = t.state(find.byType(Lounge));
        expect(state.followingUpdatesFirst, isFalse);
        expect(source.details, hasLength(23));
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'retired profile checks cannot change the next profile cards or order',
    (t) async {
      final firstLibrary = await Library.temporary();
      await firstLibrary.setFollowing('hg-100', true);
      final source = _Source()..detailGates['100'] = Completer<void>();
      final feed = HongguoFeed(source, firstLibrary, persist: false);
      await boot(t, source, profile: firstLibrary, feed: feed);
      await tap(t, find.text('追剧'));
      final retired = feed.refreshFollowingUpdates();
      expect(source.details, ['100']);
      await t.pumpWidget(const SizedBox.shrink());
      final nextLibrary = await Library.temporary();
      await nextLibrary.setFollowing('hg-200', true);
      final nextSource = _Source();
      final nextFeed = HongguoFeed(nextSource, nextLibrary, persist: false);
      await boot(t, nextSource, profile: nextLibrary, feed: nextFeed);
      await tap(t, find.text('追剧'));
      source.detailGates['100']!.complete();
      await retired;
      await t.pumpAndSettle();
      expect(feed.followingUpdates, isEmpty);
      expect(feed.followingUpdateBatchCount, 0);
      expect(nextFeed.followingUpdates.keys, ['hg-200']);
      expect(nextFeed.followingUpdateBatchCount, 1);
      expectFollowingOrder(t, ['hg-200']);
      expect(byKey('follow-status-hg-100'), findsNothing);
      expect(nextSource.details, ['200']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'following visible cards and full navigation share the sorted page order',
    (t) async {
      final library = await Library.temporary();
      final ids = [for (var index = 100; index < 126; index++) 'hg-$index'];
      for (final id in ids) {
        await library.setFollowing(id, true);
      }
      final source = _Source();
      final feed = HongguoFeed(source, library, persist: false);
      await feed.refreshFollowingUpdates();
      await boot(t, source, profile: library, feed: feed);
      await tap(t, find.text('追剧'));
      expectFollowingOrder(t, ids, visible: 24);
      source.episodesBySeries['125'] = [1, 2, 3];
      await feed.refreshFollowingUpdates();
      await t.pumpAndSettle();
      await tap(t, byKey('followingUpdatesFirst'));
      final sorted = ['hg-125', ...ids.take(25)];
      expectFollowingOrder(t, sorted, visible: 24);
      final before = source.details.length;
      await tap(t, find.text('加载更多'));
      expectFollowingOrder(t, sorted);
      await tap(t, byKey('hg-124'));
      await back(t);
      expectFollowingOrder(t, sorted);
      expect(t.widget<TextButton>(byKey('hg-124')).focusNode!.hasFocus, isTrue);
      expect(source.details, hasLength(before + 1));
      expect(source.requests, ['hot-drama']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('following updates refresh, show a badge and clear on detail', (
    t,
  ) async {
    final source = _Source();
    final library = await Library.temporary();
    await library.setFollowing('hg-100', true);
    await boot(t, source, profile: library);
    await tap(t, find.text('追剧'));
    expect(source.details, ['100']);
    expect(byKey('follow-update-hg-100'), findsNothing);

    source.episodeNumbers = [1, 2, 3];
    await tap(t, byKey('refreshFollowingUpdates'));
    expect(source.details, ['100', '100']);
    expect(byKey('follow-update-hg-100'), findsOneWidget);
    expect(find.text('更新 2 集'), findsOneWidget);

    await tap(t, byKey('hg-100'));
    expect(source.details, ['100', '100', '100']);
    await back(t);
    expect(byKey('follow-update-hg-100'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
