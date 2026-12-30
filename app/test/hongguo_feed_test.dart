import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/hongguo_feed.dart';

const _hot = 'hot-drama';
const _new = 'new-drama';
const _card = HongguoCard(id: '7714345386122431512', title: '榜单剧');
const _direct = HongguoCard(id: '123', title: '直达剧');

class _Source extends HongguoSource {
  _Source(this.rankFor);

  final Future<List<HongguoCard>> Function(String) rankFor;
  final calls = <String>[];
  int active = 0, peak = 0;

  @override
  Future<List<HongguoCard>> rank(String slug) async {
    calls.add(slug);
    active++;
    if (active > peak) peak = active;
    try {
      return await rankFor(slug);
    } finally {
      active--;
    }
  }
}

class _FollowingSource extends HongguoSource {
  List<int> episodeNumbers = [1, 2];
  bool unavailable = false;
  bool wrongEpisodeSource = false;
  bool wrongDramaId = false;
  final failedDetails = <String>{};
  Completer<void>? detailGate;
  Completer<void>? detailStarted;
  final details = <String>[];
  int active = 0;
  int peak = 0;

  @override
  Future<List<HongguoCard>> rank(String slug) async => const [];

  @override
  Future<Drama> detail(String seriesId) async {
    details.add(seriesId);
    detailStarted?.complete();
    detailStarted = null;
    active++;
    if (active > peak) peak = active;
    try {
      await detailGate?.future;
      await Future<void>.delayed(Duration.zero);
      if (unavailable || failedDetails.contains(seriesId)) {
        throw const SocketException('offline');
      }
      return Drama.online(
        id: wrongDramaId ? 'hg-999' : 'hg-$seriesId',
        title: '剧目 $seriesId',
        summary: '官网已列分集',
        genre: '短剧',
        pinyin: 'hong guo',
        sourceId: 'hongguo',
        episodes: [
          for (final number in episodeNumbers)
            Episode.online(
              id: 'hg-$seriesId-$number',
              title: '第$number集',
              remoteId: seriesId,
              sourceId: wrongEpisodeSource ? 'blender' : 'hongguo',
              sourceUrl: Uri.https('hongguoduanju.com', '/player/$seriesId'),
            ),
        ],
      );
    } finally {
      active--;
    }
  }
}

HongguoFeed _feed(Library library, _Source source) {
  final feed = HongguoFeed(source, library);
  addTearDown(() async {
    feed.dispose();
    await feed.flush();
  });
  return feed;
}

void main() {
  test(
    'following clock records successful checks and batch counts ignore reads',
    () async {
      final library = await Library.temporary();
      addTearDown(library.dispose);
      await library.setFollowing('hg-123', true);
      final source = _FollowingSource();
      var now = DateTime(2026, 12, 30, 9, 7);
      final feed = HongguoFeed(source, library, persist: false, now: () => now);
      addTearDown(feed.dispose);
      expect(feed.followingUpdateBatchCount, 0);
      await feed.refreshFollowingUpdates();
      expect(feed.followingUpdateBatchCount, 1);
      final first = feed.followingUpdates['hg-123']!;
      expect(first.checkedAt, now.millisecondsSinceEpoch);
      expect(first.seenThrough, 2);

      now = DateTime(2027, 1, 2, 18, 4);
      source.unavailable = true;
      await feed.refreshFollowingUpdates();
      expect(feed.followingUpdateBatchCount, 2);
      expect(feed.followingUpdates['hg-123']!.checkedAt, first.checkedAt);
      source.unavailable = false;
      source.episodeNumbers = [1, 2, 4];
      await feed.markFollowingSeen(await source.detail('123'));
      expect(
        feed.followingUpdates['hg-123']!.checkedAt,
        now.millisecondsSinceEpoch,
      );
      expect(feed.followingUpdates['hg-123']!.newEpisodeCount, 0);
      expect(feed.followingUpdateBatchCount, 2);
      await feed.remember(_direct);
      await feed.clearFollowingUpdate('hg-123');
      await feed.retryFailedFollowingUpdates();
      expect(feed.followingUpdateBatchCount, 2);
      expect(source.details, ['123', '123', '123']);
      await library.setFollowing('hg-123', false);
      await feed.refreshFollowingUpdates();
      expect(feed.followingUpdateBatchCount, 2);
      expect(source.details, hasLength(3));
    },
  );

  test(
    'empty and invalid following batches cannot publish a completion',
    () async {
      final library = await Library.temporary();
      addTearDown(library.dispose);
      final source = _FollowingSource();
      final feed = HongguoFeed(source, library, persist: false);
      addTearDown(feed.dispose);
      await feed.refreshFollowingUpdates();
      await library.setFollowing('hg-invalid', true);
      await feed.refreshFollowingUpdates();
      expect(feed.followingUpdateBatchCount, 0);
      expect(feed.followingUpdateFailed, {'hg-invalid'});
      expect(source.details, isEmpty);
    },
  );

  for (final disposed in [false, true]) {
    test(
      'a ${disposed ? 'disposed' : 'unfollowed'} request cannot publish a batch',
      () async {
        final library = await Library.temporary();
        addTearDown(library.dispose);
        await library.setFollowing('hg-123', true);
        final source = _FollowingSource()..detailGate = Completer<void>();
        final started = source.detailStarted = Completer<void>();
        final feed = HongguoFeed(source, library, persist: false);
        if (!disposed) addTearDown(feed.dispose);
        final refresh = feed.refreshFollowingUpdates();
        await started.future;
        if (disposed) {
          feed.dispose();
        } else {
          await library.setFollowing('hg-123', false);
          await feed.clearFollowingUpdate('hg-123');
        }
        source.detailGate!.complete();
        await refresh;
        expect(feed.followingUpdateBatchCount, 0);
        expect(feed.followingUpdates, isEmpty);
        expect(source.details, ['123']);
      },
    );
  }

  test(
    'following updates set a baseline, retain cache and isolate profiles',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'following-updates-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final firstFile = File('${directory.path}/first/library.json');
      final secondFile = File('${directory.path}/second/library.json');
      final firstLibrary = Library(firstFile);
      final secondLibrary = Library(secondFile);
      addTearDown(firstLibrary.dispose);
      addTearDown(secondLibrary.dispose);
      await firstLibrary.setFollowing('hg-123', true);
      await secondLibrary.setFollowing('hg-123', true);

      final source = _FollowingSource();
      final firstFeed = HongguoFeed(source, firstLibrary);
      addTearDown(firstFeed.dispose);
      await firstFeed.refreshFollowingUpdates();
      expect(firstFeed.newFollowingEpisodeCount, 0);

      source.episodeNumbers = [1, 2, 3];
      await firstFeed.refreshFollowingUpdates();
      expect(firstFeed.newFollowingEpisodeCount, 1);

      source.unavailable = true;
      await firstFeed.refreshFollowingUpdates();
      expect(firstFeed.followingUpdateFailed, {'hg-123'});
      expect(firstFeed.newFollowingEpisodeCount, 1);
      expect(firstFeed.followingUpdates['hg-123']?.episodeNumbers, [1, 2, 3]);

      final reopenedFeed = HongguoFeed(source, firstLibrary);
      addTearDown(reopenedFeed.dispose);
      await reopenedFeed.refreshFollowingUpdates();
      expect(reopenedFeed.followingUpdates['hg-123']?.episodeNumbers, [
        1,
        2,
        3,
      ]);
      expect(reopenedFeed.newFollowingEpisodeCount, 1);

      source.unavailable = false;
      source.episodeNumbers = [1, 2, 3, 4];
      final secondFeed = HongguoFeed(source, secondLibrary);
      addTearDown(secondFeed.dispose);
      await secondFeed.refreshFollowingUpdates();
      expect(secondFeed.newFollowingEpisodeCount, 0);
      source.episodeNumbers = [1, 2, 3, 4, 5];
      await secondFeed.refreshFollowingUpdates();
      expect(secondFeed.newFollowingEpisodeCount, 1);
      await secondLibrary.setFollowing('hg-123', false);
      expect(secondFeed.newFollowingEpisodeCount, 0);
      await secondFeed.clearFollowingUpdate('hg-123');
      expect(secondFeed.followingUpdates, isEmpty);
    },
  );

  test(
    'following refresh coalesces repeated requests and caps concurrency',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'following-refresh-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final library = Library(File('${directory.path}/library.json'));
      addTearDown(library.dispose);
      for (final id in ['hg-101', 'hg-102', 'hg-103', 'hg-104']) {
        await library.setFollowing(id, true);
      }
      final source = _FollowingSource();
      final feed = HongguoFeed(source, library);
      addTearDown(feed.dispose);
      await Future.wait([
        feed.refreshFollowingUpdates(),
        feed.refreshFollowingUpdates(),
      ]);
      expect(source.details, ['101', '102', '103', '104']);
      expect(source.peak, lessThanOrEqualTo(3));
      expect(feed.followingUpdateBatchCount, 1);
    },
  );

  test('unfollowed active titles do not strand the remaining batch', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    for (final id in ['hg-101', 'hg-102', 'hg-103', 'hg-104']) {
      await library.setFollowing(id, true);
    }
    final source = _FollowingSource()..detailGate = Completer<void>();
    final started = source.detailStarted = Completer<void>();
    final feed = HongguoFeed(source, library, persist: false);
    addTearDown(feed.dispose);
    final refresh = feed.refreshFollowingUpdates();
    await started.future;
    expect(source.details, ['101', '102', '103']);
    expect(source.active, 3);
    for (final id in ['hg-101', 'hg-102', 'hg-103']) {
      await library.setFollowing(id, false);
      await feed.clearFollowingUpdate(id);
    }
    expect(feed.followingUpdateLoading, {'hg-104'});
    source.detailGate!.complete();
    await refresh;
    expect(source.details, ['101', '102', '103', '104']);
    expect(source.peak, 3);
    expect(source.active, 0);
    expect(feed.followingUpdateLoading, isEmpty);
    expect(feed.followingUpdateFailed, isEmpty);
    expect(feed.followingUpdates.keys, ['hg-104']);
    expect(feed.followingUpdates['hg-104']!.newEpisodeCount, 0);
    expect(feed.followingUpdateBatchCount, 1);

    await feed.refreshFollowingUpdates();
    expect(source.details, ['101', '102', '103', '104', '104']);
    expect(feed.followingUpdateLoading, isEmpty);
    expect(feed.followingUpdateBatchCount, 2);
  });

  test('failed unfollowed titles do not restore retired batch state', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    for (final id in ['hg-101', 'hg-102', 'hg-103', 'hg-104']) {
      await library.setFollowing(id, true);
    }
    final source = _FollowingSource()
      ..detailGate = Completer<void>()
      ..failedDetails.addAll(['101', '102', '103']);
    final started = source.detailStarted = Completer<void>();
    final feed = HongguoFeed(source, library, persist: false);
    addTearDown(feed.dispose);
    final refresh = feed.refreshFollowingUpdates();
    await started.future;
    expect(source.details, ['101', '102', '103']);
    expect(source.active, 3);
    for (final id in ['hg-101', 'hg-102', 'hg-103']) {
      await library.setFollowing(id, false);
      await feed.clearFollowingUpdate(id);
    }
    expect(feed.followingUpdateLoading, {'hg-104'});
    source.detailGate!.complete();
    await refresh;
    expect(source.details, ['101', '102', '103', '104']);
    expect(source.peak, 3);
    expect(source.active, 0);
    expect(feed.followingUpdateFailed, isEmpty);
    expect(feed.followingUpdateLoading, isEmpty);
    expect(feed.followingUpdates.keys, ['hg-104']);
    expect(feed.followingUpdates['hg-104']!.newEpisodeCount, 0);
    expect(feed.followingUpdateBatchCount, 1);

    await feed.retryFailedFollowingUpdates();
    expect(source.details, ['101', '102', '103', '104']);
    expect(feed.followingUpdateBatchCount, 1);
    await feed.refreshFollowingUpdates();
    expect(source.details, ['101', '102', '103', '104', '104']);
    expect(feed.followingUpdateLoading, isEmpty);
    expect(feed.followingUpdateFailed, isEmpty);
    expect(feed.followingUpdateBatchCount, 2);
  });

  test('following refresh rejects an episode from another source', () async {
    final directory = await Directory.systemTemp.createTemp(
      'following-source-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final library = Library(File('${directory.path}/library.json'));
    addTearDown(library.dispose);
    await library.setFollowing('hg-123', true);
    final source = _FollowingSource()..wrongEpisodeSource = true;
    final feed = HongguoFeed(source, library);
    addTearDown(feed.dispose);

    await feed.refreshFollowingUpdates();

    expect(feed.followingUpdateFailed, {'hg-123'});
    expect(feed.followingUpdates, isEmpty);
  });

  test('following refresh rejects a mismatched drama identity', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    await library.setFollowing('hg-123', true);
    final source = _FollowingSource()..wrongDramaId = true;
    final feed = HongguoFeed(source, library, persist: false);
    addTearDown(feed.dispose);
    await feed.refreshFollowingUpdates();
    expect(feed.followingUpdates, isEmpty);
    expect(feed.followingUpdateFailed, {'hg-123'});
    expect(feed.followingUpdateBatchCount, 1);
  });

  test('a retired mode refresh does not block the next refresh', () async {
    final directory = await Directory.systemTemp.createTemp(
      'following-mode-switch-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final library = Library(File('${directory.path}/library.json'));
    addTearDown(library.dispose);
    await library.setFollowing('hg-123', true);
    final source = _FollowingSource()..detailGate = Completer<void>();
    final feed = HongguoFeed(source, library);
    addTearDown(feed.dispose);

    final firstStarted = source.detailStarted = Completer<void>();
    final retired = feed.refreshFollowingUpdates();
    await firstStarted.future;
    expect(source.details, ['123']);
    await feed.setLocalOnly(true);
    expect(feed.followingUpdateLoading, isEmpty);
    expect(feed.followingUpdateBatchCount, 0);
    await feed.setLocalOnly(false);
    await feed.start();
    final secondStarted = source.detailStarted = Completer<void>();
    final current = feed.refreshFollowingUpdates();
    await secondStarted.future;
    expect(source.details, ['123', '123']);

    source.detailGate!.complete();
    await Future.wait([retired, current]);
    expect(feed.followingUpdates['hg-123']?.episodeNumbers, [1, 2]);
    expect(feed.newFollowingEpisodeCount, 0);
    expect(feed.followingUpdateBatchCount, 1);
  });

  test('cold start distinguishes offline from an empty hot board', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    var offline = true;
    final source = _Source((_) async {
      if (offline) throw const SocketException('offline');
      return [];
    });
    final feed = _feed(library, source);
    expect(feed.localOnly, isFalse);
    await Future.wait([feed.start(), feed.start()]);
    expect(source.calls, [_hot]);
    expect(feed.failed, {_hot});
    expect(feed.loaded, isEmpty);
    expect(feed.cards, isEmpty);

    offline = false;
    await feed.retryFailed();
    await feed.start();
    await feed.retryFailed();
    expect(source.calls, [_hot, _hot]);
    expect(feed.loaded, {_hot});
    expect(feed.failed, isEmpty);
    expect(feed.cardsFor(_hot), isEmpty);
  });

  test('discovery and search share workers and retry only failures', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    final slugs = hongguoRanks.keys.toList();
    final first = Completer<void>();
    var failNew = true;
    final source = _Source((slug) async {
      if (slug == slugs.first) await first.future;
      await Future<void>.delayed(Duration.zero);
      if (slug == slugs.last) first.complete();
      if (slug == _new && failNew) throw const FormatException();
      if (slug == slugs[3]) return [];
      return [
        HongguoCard(id: '123', title: slug),
        HongguoCard(id: '42${slugs.indexOf(slug)}', title: '同名剧'),
      ];
    });
    final feed = _feed(library, source);
    final start = feed.start();
    expect(feed.load(_hot, refresh: true), same(start));
    final search = feed.loadAll();
    expect(feed.loading, slugs.toSet());
    await Future.wait([start, search, feed.loadAll(), feed.load(_new)]);
    expect(source.calls, [_hot, ...slugs.where((s) => s != _hot)]);
    expect(source.peak, 3);
    expect(feed.loading, isEmpty);
    expect(feed.failed, {_new});
    expect(feed.loaded, contains(slugs[3]));
    expect(feed.cardsFor(slugs[3]), isEmpty);
    expect(feed.cards.first.title, slugs.first);
    expect(feed.cards.map((card) => card.id), [
      '123',
      '420',
      '421',
      '422',
      '425',
      '426',
      '427',
    ]);
    expect(feed.cardsFor(_hot).clear, throwsUnsupportedError);
    expect(feed.cards.clear, throwsUnsupportedError);

    failNew = false;
    await Future.wait([feed.retryFailed(), feed.retryFailed()]);
    await feed.loadAll();
    expect(source.calls.length, 9);
    expect(source.calls.last, _new);
    expect(feed.failed, isEmpty);
    expect(feed.loaded, slugs.toSet());
    expect(feed.cards[4].id, '424');
  });

  test('failed refresh keeps the last result until retry succeeds', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    var attempt = 0;
    final source = _Source((_) async {
      attempt++;
      if (attempt == 2) throw TimeoutException('offline');
      return [attempt == 1 ? _card : _direct];
    });
    final feed = _feed(library, source);
    await feed.start();
    await feed.load(_hot, refresh: true);
    expect(feed.failed, {_hot});
    expect(feed.cards, [_card]);
    await feed.retryFailed();
    expect(feed.cards, [_direct]);
    expect(feed.failed, isEmpty);
    expect(source.calls, [_hot, _hot, _hot]);
  });

  test(
    'refreshVisible keeps the cached board and refreshes requested boards',
    () async {
      final library = await Library.temporary();
      addTearDown(library.dispose);
      var attempt = 0;
      final source = _Source((slug) async {
        attempt++;
        if (attempt == 2) throw const SocketException('offline');
        return [HongguoCard(id: '$slug-$attempt', title: '$slug $attempt')];
      });
      final feed = _feed(library, source);
      await feed.start();
      expect(feed.cardsFor(_hot).single.title, '$_hot 1');

      await feed.refreshVisible(_hot);
      expect(feed.cardsFor(_hot).single.title, '$_hot 1');
      expect(feed.failed, {_hot});

      await feed.retryFailed();
      expect(feed.cardsFor(_hot).single.title, '$_hot 3');
      expect(feed.failed, isEmpty);
      expect(source.calls, [_hot, _hot, _hot]);
    },
  );

  test('combined refresh does not request untouched boards', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    final source = _Source(
      (slug) async => [HongguoCard(id: slug, title: slug)],
    );
    final feed = _feed(library, source);
    await feed.load(_hot);
    await feed.refreshVisible(null);
    expect(source.calls, [_hot, _hot]);
  });

  test('exposes cached board update time while refreshing', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    final source = _Source((_) async => [_card]);
    final feed = _feed(library, source);
    await feed.start();
    expect(feed.updatedAt(_hot), isNotNull);
    expect(feed.updatedAt(_hot), greaterThan(0));
  });

  test('switching modes drops queued jobs and ignores old responses', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    final pending = Completer<List<HongguoCard>>();
    var stale = true;
    final source = _Source((_) async {
      if (stale) return pending.future;
      return [_direct];
    });
    final feed = _feed(library, source);
    final search = feed.loadAll();
    await Future<void>.delayed(Duration.zero);
    expect(source.active, 3);
    await feed.setLocalOnly(true);
    await search;
    await feed.loadAll(refresh: true);
    await feed.start();
    expect(feed.loading, isEmpty);
    expect(feed.localOnly, isTrue);
    expect(source.calls.length, 3);
    stale = false;
    await feed.setLocalOnly(false);
    pending.complete([_card]);
    await feed.start();
    expect(source.peak, 3);
    expect(source.calls.length, 4);
    expect(source.calls.last, _hot);
    expect(feed.cards, [_direct]);
    expect(feed.find(_card.id), isNull);
  });

  test('disposal discards active and queued work silently', () async {
    final library = await Library.temporary();
    addTearDown(library.dispose);
    final pending = Completer<List<HongguoCard>>();
    final source = _Source((_) => pending.future);
    final feed = HongguoFeed(source, library);
    final search = feed.loadAll();
    await Future<void>.delayed(Duration.zero);
    expect(source.active, 3);
    feed.addListener(() => fail('late notification'));
    feed.dispose();
    pending.complete([_card]);
    await search;
    await Future<void>.delayed(Duration.zero);
    expect(source.calls, hasLength(3));
    expect(feed.cards, isEmpty);
  });

  group('persistent feed', () {
    late Directory directory;
    late File file;
    late Library library;
    late File cache;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('xingyu-feed-');
      file = File.fromUri(directory.uri.resolve('library.json'));
      library = Library(file);
      cache = library.hongguoCacheFile!;
    });

    tearDown(() async {
      library.dispose();
      await directory.delete(recursive: true);
    });

    test('restores summaries before refresh and keeps them offline', () async {
      final poster = Uri.parse('https://p3-novel.byteimg.com/novel-pic/a');
      final card = HongguoCard(id: _card.id, title: '首页', posterUrl: poster);
      final first = _feed(library, _Source((_) async => [card]));
      await first.start();
      await first.flush();
      final disk = jsonDecode(await cache.readAsString());
      expect(disk['boards'][_hot]['updatedAt'], greaterThan(0));
      expect(await file.exists(), isFalse);
      expect(await File('${file.path}.lock').exists(), isFalse);

      final offline = Completer<List<HongguoCard>>();
      final requested = Completer<void>();
      var failRefresh = true;
      final source = _Source((_) async {
        if (failRefresh) {
          requested.complete();
          return offline.future;
        }
        return [];
      });
      final resumed = _feed(library, source);
      final loading = resumed.start();
      await requested.future;
      expect(resumed.loading, {_hot});
      expect(resumed.cardsFor(_hot).single.posterUrl, poster);
      expect(resumed.cards.single.id, _card.id);
      offline.completeError(const SocketException('offline'));
      await loading;
      expect(resumed.failed, {_hot});
      expect(resumed.find(_card.id)?.title, '首页');
      failRefresh = false;
      await resumed.retryFailed();
      await resumed.flush();
      expect(resumed.cards, isEmpty);
      expect(resumed.loaded, {_hot});
      final updated = jsonDecode(await cache.readAsString());
      expect(updated['boards'][_hot]['cards'], isEmpty);
    });

    test('local mode skips requests, temporary mode skips saves', () async {
      final source = _Source((_) async => [_card]);
      final first = _feed(library, source);
      await first.setLocalOnly(true);
      await library.saveProgress('tide-1', 9);
      final original = await file.readAsString();
      final reopened = Library(file);
      addTearDown(reopened.dispose);
      await reopened.load();
      final local = _feed(reopened, source);
      await local.start();
      await local.loadAll(refresh: true);
      await local.retryFailed();
      expect(local.localOnly, isTrue);
      expect(source.calls, isEmpty);
      final temporary = await Library.temporary(source: reopened);
      addTearDown(temporary.dispose);
      expect(temporary.hongguoCacheFile, isNull);
      final detached = _feed(temporary, source);
      await detached.start();
      expect(source.calls, isEmpty);
      await detached.setLocalOnly(false);
      await detached.start();
      await detached.remember(_direct);
      await detached.flush();
      expect(source.calls, [_hot]);
      expect(detached.find('123')?.title, '直达剧');
      expect(await cache.exists(), isFalse);
      expect(await file.readAsString(), original);
    });

    test('remembers personal entries across windows and refreshes', () async {
      final other = Library(file);
      addTearDown(other.dispose);
      final source = _Source((_) async => []);
      final first = _feed(library, source);
      final second = _feed(other, source);
      final key = 'hg-${_card.id}';
      await Future.wait([
        first.remember(_card),
        second.remember(_direct),
        first.start(),
        second.load(_new),
        library.setFavorite(key, true),
        other.setFollowing('hg-123', true),
        library.saveProgress('$key-1', 8),
        other.saveProgress('tide-1', 12),
      ]);
      await Future.wait([first.flush(), second.flush()]);
      final saved = jsonDecode(await cache.readAsString());
      expect(saved['boards'].keys, unorderedEquals([_hot, _new]));
      final reopened = Library(file);
      addTearDown(reopened.dispose);
      await reopened.load();
      final restored = _feed(reopened, source);
      await restored.start();
      expect(restored.cards, isEmpty);
      expect(restored.find(_card.id)?.title, '榜单剧');
      expect(restored.find('123')?.title, '直达剧');
      expect(reopened.favorites, {key});
      expect(reopened.following, {'hg-123'});
      expect(reopened.progress, {'$key-1': 8, 'tide-1': 12});
    });

    test('corrupt and unwritable caches allow browsing and recovery', () async {
      await cache.writeAsString('{');
      final blocker = await Directory('${cache.path}.tmp').create();
      final feed = _feed(library, _Source((_) async => [_card]));
      await feed.start();
      await feed.flush();
      expect(feed.cards, [_card]);
      expect(feed.failed, isEmpty);
      expect(await cache.readAsString(), '{');
      await blocker.delete();
      await feed.load(_hot, refresh: true);
      await feed.remember(
        HongguoCard(
          id: '123',
          title: '直达剧',
          posterUrl: Uri.parse('https://example.org/media/first.mp4'),
        ),
      );
      final text = await cache.readAsString();
      expect(text, isNot(contains('.mp4')));
      expect(jsonDecode(text)['boards'][_hot]['cards'].single['id'], _card.id);
      expect(await file.exists(), isFalse);
    });

    test('a future cache version is never replaced', () async {
      const future = '{"version":2,"boards":{}}';
      await cache.writeAsString(future);
      final feed = _feed(library, _Source((_) async => [_card]));
      await feed.start();
      await feed.remember(_direct);
      expect(feed.cards, [_card]);
      expect(await cache.readAsString(), future);
    });
  });
}
