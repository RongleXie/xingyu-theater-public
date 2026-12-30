import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'hongguo.dart';

/// Shared by discovery, rankings and search. Cached cards are immediately
/// usable, but only a successful response counts as loaded in this session.
class HongguoFeed extends ChangeNotifier {
  HongguoFeed(
    this._source,
    this._library, {
    this.persist = true,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _localOnly = _library.preferences.localOnly;

  final HongguoSource _source;
  final Library _library;
  final bool persist;
  final DateTime Function() _now;
  final _cache = _FeedCache();
  late final Future<void> _restored = _restore();
  Future<void> _writing = Future<void>.value();
  final _pending = <String, Completer<void>>{};
  final _waiting = Queue<String>();
  final _loaded = <String>{};
  final _failed = <String>{};
  final _byId = <String, HongguoCard>{};
  final _followingLoading = <String>{};
  final _followingFailed = <String>{};
  Future<void>? _followingRefresh;
  int _followingGeneration = 0;
  int _followingUpdateBatchCount = 0;
  var _active = 0;
  var _disposed = false;
  bool _localOnly;

  bool get localOnly => _localOnly;
  int? updatedAt(String slug) => _cache.boards[slug]?.updatedAt;
  Set<String> get loading => Set.unmodifiable(_pending.keys);
  Set<String> get failed => Set.unmodifiable(_failed);
  Set<String> get loaded => Set.unmodifiable(_loaded);
  List<HongguoCard> get cards => List.unmodifiable(_byId.values);
  Map<String, HongguoFollowUpdate> get followingUpdates =>
      Map.unmodifiable(_cache.followingUpdates);
  Set<String> get followingUpdateLoading => Set.unmodifiable(_followingLoading);
  Set<String> get followingUpdateFailed => Set.unmodifiable(_followingFailed);

  /// Completed current batches that issued a detail request for a title that
  /// is still followed. Read-state and cache changes leave this count unchanged.
  int get followingUpdateBatchCount => _followingUpdateBatchCount;
  int get newFollowingEpisodeCount => _library.following.fold(0, (total, id) {
    final update = _cache.followingUpdates[id];
    return total + (update?.newEpisodeCount ?? 0);
  });

  List<HongguoCard> cardsFor(String slug) =>
      _cache.boards[slug]?.cards ?? const [];

  HongguoCard? find(String id) => _cache.remembered[id] ?? _byId[id];

  void _index() {
    _byId.clear();
    for (final slug in hongguoRanks.keys) {
      for (final card in cardsFor(slug)) {
        _byId.putIfAbsent(card.id, () => card);
      }
    }
  }

  Future<void> _restore() async {
    final file = _library.hongguoCacheFile;
    if (file == null) return;
    try {
      final saved = await _FeedCache.read(file);
      if (_disposed || saved == null) return;
      _cache.boards.addAll(saved.boards);
      _cache.followingUpdates.addAll(saved.followingUpdates);
      for (final entry in saved.remembered.entries) {
        _cache.remembered.putIfAbsent(entry.key, () => entry.value);
      }
      _index();
      if (saved.boards.isNotEmpty ||
          saved.remembered.isNotEmpty ||
          saved.followingUpdates.isNotEmpty) {
        notifyListeners();
      }
    } on FileSystemException {
      // A missing or unreadable cache must not block online browsing.
    }
  }

  Future<void> start() => localOnly ? _restored : load('hot-drama');

  Future<void> setLocalOnly(bool value) {
    if (_disposed || value == localOnly) return Future<void>.value();
    _localOnly = value;
    if (value) {
      _followingGeneration++;
      _followingRefresh = null;
      _followingLoading.clear();
      _followingFailed.clear();
      _cancelPending();
      _loaded.clear();
      _failed.clear();
      notifyListeners();
    } else {
      unawaited(start());
    }
    return _library.savePreferences(localOnly: value);
  }

  /// Refresh only currently followed Hongguo titles, preserving the last
  /// successful snapshot for each title that is unavailable.
  Future<void> refreshFollowingUpdates() {
    return _runFollowingRefresh(_refreshFollowingUpdates);
  }

  Future<void> _runFollowingRefresh(Future<void> Function() action) {
    if (_disposed || localOnly) return Future<void>.value();
    final pending = _followingRefresh;
    if (pending != null) return pending;
    final refresh = action();
    _followingRefresh = refresh;
    return refresh.whenComplete(() {
      if (identical(_followingRefresh, refresh)) _followingRefresh = null;
    });
  }

  Future<void> retryFailedFollowingUpdates() {
    if (_followingFailed.isEmpty || _disposed || localOnly) {
      return Future<void>.value();
    }
    final failed = Set<String>.of(_followingFailed);
    return _runFollowingRefresh(() => _refreshFollowingUpdates(only: failed));
  }

  Future<void> _refreshFollowingUpdates({Set<String>? only}) async {
    await _restored;
    if (_disposed || localOnly) return;
    final ids =
        _library.following
            .where((id) => id.startsWith('hg-'))
            .where((id) => only == null || only.contains(id))
            .toList()
          ..sort();
    if (ids.isEmpty) {
      _followingLoading.clear();
      _followingFailed.clear();
      notifyListeners();
      return;
    }
    final generation = ++_followingGeneration;
    bool current() =>
        !_disposed && !localOnly && generation == _followingGeneration;
    _followingLoading
      ..clear()
      ..addAll(ids);
    _followingFailed.clear();
    notifyListeners();
    var next = 0;
    final requested = <String>{};
    Future<void> worker() async {
      while (current() && next < ids.length) {
        final id = ids[next++];
        final seriesId = parseHongguoId(id.substring(3));
        try {
          if (seriesId == null) throw const FormatException('无效的红果剧目');
          requested.add(id);
          final drama = await _source.detail(seriesId);
          if (!current()) return;
          if (!_library.following.contains(id)) continue;
          final numbers = _episodeNumbers(drama, seriesId);
          final previous = _cache.followingUpdates[id];
          final update = HongguoFollowUpdate(
            episodeNumbers: numbers,
            // Existing follow records have no historical snapshot. The first
            // successful check establishes a baseline without false alerts.
            seenThrough: previous?.seenThrough ?? numbers.last,
            checkedAt: _now().millisecondsSinceEpoch,
          );
          _cache.followingUpdates[id] = update;
          _followingFailed.remove(id);
          _writing = _save((cache) => cache.followingUpdates[id] = update);
          await _writing;
        } on Exception {
          if (current() && _library.following.contains(id)) {
            _followingFailed.add(id);
          }
        } finally {
          if (current()) {
            _followingLoading.remove(id);
            notifyListeners();
          }
        }
      }
    }

    await Future.wait([
      for (
        var workerIndex = 0;
        workerIndex < (ids.length < 3 ? ids.length : 3);
        workerIndex++
      )
        worker(),
    ]);
    if (current()) {
      if (requested.any(_library.following.contains)) {
        _followingUpdateBatchCount++;
      }
      notifyListeners();
    }
  }

  /// Mark the explicitly listed episodes as seen after a verified detail is
  /// opened. This only changes state for a title in the current profile.
  Future<void> markFollowingSeen(Drama drama) async {
    await _restored;
    if (_disposed || !_library.following.contains(drama.id)) return;
    final seriesId = parseHongguoId(
      drama.id.startsWith('hg-') ? drama.id.substring(3) : '',
    );
    if (seriesId == null) throw const FormatException('无效的红果剧目');
    final numbers = _episodeNumbers(drama, seriesId);
    final id = 'hg-$seriesId';
    final update = HongguoFollowUpdate(
      episodeNumbers: numbers,
      seenThrough: numbers.last,
      checkedAt: _now().millisecondsSinceEpoch,
    );
    _cache.followingUpdates[id] = update;
    _writing = _save((cache) => cache.followingUpdates[id] = update);
    notifyListeners();
    await _writing;
  }

  Future<void> clearFollowingUpdate(String id) async {
    await _restored;
    if (_disposed) return;
    _cache.followingUpdates.remove(id);
    _followingFailed.remove(id);
    _followingLoading.remove(id);
    _writing = _save((cache) => cache.followingUpdates.remove(id));
    notifyListeners();
    await _writing;
  }

  static List<int> _episodeNumbers(Drama drama, String seriesId) {
    if (drama.id != 'hg-$seriesId' || drama.sourceId != 'hongguo') {
      throw const FormatException('红果剧目信息不匹配');
    }
    final numbers = <int>{};
    for (final episode in drama.episodes) {
      final prefix = 'hg-$seriesId-';
      if (episode.remoteId != seriesId ||
          episode.sourceId != 'hongguo' ||
          !episode.id.startsWith(prefix)) {
        throw const FormatException('红果分集与当前剧目不匹配');
      }
      final number = int.tryParse(episode.id.substring(prefix.length));
      if (number == null || number < 1 || episode.id != '$prefix$number') {
        throw const FormatException('红果分集序号无效');
      }
      if (!numbers.add(number)) {
        throw const FormatException('红果分集序号重复');
      }
    }
    if (numbers.isEmpty) throw const FormatException('红果剧目没有已列分集');
    return numbers.toList()..sort();
  }

  Future<void> load(String slug, {bool refresh = false}) {
    if (_disposed || localOnly) return Future<void>.value();
    if (!hongguoRanks.containsKey(slug)) {
      return Future.error(const FormatException('无效的红果榜单'));
    }
    final existing = _pending[slug];
    if (existing != null) return existing.future;
    if (!refresh && (_loaded.contains(slug) || _failed.contains(slug))) {
      return Future<void>.value();
    }
    final task = Completer<void>();
    _pending[slug] = task;
    _waiting.add(slug);
    _drain();
    notifyListeners();
    return task.future;
  }

  Future<void> loadAll({bool refresh = false}) async {
    await Future.wait([
      for (final slug in hongguoRanks.keys) load(slug, refresh: refresh),
    ]);
  }

  /// Refresh the board currently visible to the user. Combined search only
  /// refreshes boards that have already been requested, plus failed boards.
  /// This keeps a manual refresh bounded and preserves untouched cache data.
  Future<void> refreshVisible(String? slug) {
    if (slug != null) return load(slug, refresh: true);
    final targets = <String>{..._loaded, ..._failed};
    if (targets.isEmpty) return loadAll(refresh: true);
    return Future.wait([
      for (final board in hongguoRanks.keys)
        if (targets.contains(board)) load(board, refresh: true),
    ]);
  }

  Future<void> retryFailed() async {
    await Future.wait([for (final slug in failed) load(slug, refresh: true)]);
  }

  void _drain() {
    while (_active < 3 && _waiting.isNotEmpty) {
      final slug = _waiting.removeFirst();
      _active++;
      unawaited(_fetch(slug, _pending[slug]!));
    }
  }

  Future<void> _fetch(String slug, Completer<void> task) async {
    // A fresh request for the same slug may exist after a local-mode switch.
    bool current() => identical(_pending[slug], task);
    try {
      await _restored;
      if (!current()) return;
      final result = await _source.rank(slug);
      if (!current()) return;
      final board = _Board(DateTime.now().millisecondsSinceEpoch, result);
      _cache.boards[slug] = board;
      _index();
      _loaded.add(slug);
      _failed.remove(slug);
      _writing = _save((cache) => cache.boards[slug] = board);
    } on Exception {
      if (current()) _failed.add(slug);
    } finally {
      _active--;
      if (current()) {
        _pending.remove(slug);
        task.complete();
        notifyListeners();
      }
      _drain();
    }
  }

  void _cancelPending() {
    _waiting.clear();
    for (final task in _pending.values) {
      task.complete();
    }
    _pending.clear();
  }

  /// Direct lookups and personal entries must survive rotation off a board.
  Future<void> remember(HongguoCard card) {
    if (_disposed) return Future<void>.value();
    _cache.remembered[card.id] = card;
    _writing = _save((cache) => cache.remembered[card.id] = card);
    notifyListeners();
    return _writing;
  }

  Future<void> _save(void Function(_FeedCache) update) async {
    if (!persist) return;
    try {
      await _library.updateHongguoCache((file) async {
        final cache = await _FeedCache.read(file);
        if (cache == null) return;
        update(cache);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(cache.toJson()), flush: true);
        await temp.rename(file.path);
      });
    } on FileSystemException {
      // The cache is optional. Keep serving the in-memory snapshot.
    }
  }

  Future<void> flush() => _writing;

  @override
  void dispose() {
    _disposed = true;
    _followingGeneration++;
    _cancelPending();
    super.dispose();
  }
}

class _Board {
  _Board(this.updatedAt, List<HongguoCard> cards)
    : cards = List.unmodifiable(cards);

  final int updatedAt;
  final List<HongguoCard> cards;

  Map<String, Object> toJson() => {
    'updatedAt': updatedAt,
    'cards': cards.map(_cardJson).toList(),
  };
}

@immutable
class HongguoFollowUpdate {
  HongguoFollowUpdate({
    required List<int> episodeNumbers,
    required this.seenThrough,
    required this.checkedAt,
  }) : episodeNumbers = List.unmodifiable(episodeNumbers);

  final List<int> episodeNumbers;
  final int seenThrough;
  final int checkedAt;

  int get newEpisodeCount =>
      episodeNumbers.where((number) => number > seenThrough).length;

  Map<String, Object> toJson(String id) => {
    'id': id,
    'episodeNumbers': episodeNumbers,
    'seenThrough': seenThrough,
    'checkedAt': checkedAt,
  };
}

Map<String, Object> _cardJson(HongguoCard card) {
  final poster = HongguoSource.poster(card.posterUrl?.toString());
  return {
    'id': card.id,
    'title': card.title,
    if (poster != null) 'posterUrl': poster.toString(),
  };
}

List<HongguoCard> _readCards(List<Object?> items) {
  final seen = <String>{};
  final cards = <HongguoCard>[];
  for (final item in items.whereType<Map<String, dynamic>>()) {
    if (item case {'id': String id, 'title': String title}) {
      if (parseHongguoId(id) != id || title.trim().isEmpty || !seen.add(id)) {
        continue;
      }
      cards.add(
        HongguoCard(
          id: id,
          title: title.trim(),
          posterUrl: HongguoSource.poster(item['posterUrl']),
        ),
      );
    }
  }
  return cards;
}

class _FeedCache {
  final boards = <String, _Board>{};
  final remembered = <String, HongguoCard>{};
  final followingUpdates = <String, HongguoFollowUpdate>{};

  /// Never replace a cache written by a newer application.
  static Future<_FeedCache?> read(File file) async {
    final cache = _FeedCache();
    try {
      final data = jsonDecode(utf8.decode(await file.readAsBytes()));
      if (data case {'version': int version} when version > 1) return null;
      if (data case {'version': 1, 'boards': Map<String, dynamic> boards}) {
        for (final slug in hongguoRanks.keys) {
          if (boards[slug] case {
            'updatedAt': int updatedAt,
            'cards': List<Object?> items,
          }) {
            cache.boards[slug] = _Board(updatedAt, _readCards(items));
          }
        }
        if (data['remembered'] case List<Object?> items) {
          for (final card in _readCards(items)) {
            cache.remembered[card.id] = card;
          }
        }
        if (data['followingUpdates'] case List<Object?> items) {
          for (final item in items.whereType<Map<String, dynamic>>()) {
            final id = item['id'];
            final numbers = item['episodeNumbers'];
            final seenThrough = item['seenThrough'];
            final checkedAt = item['checkedAt'];
            if (id is! String ||
                !id.startsWith('hg-') ||
                parseHongguoId(id.substring(3)) == null ||
                numbers is! List ||
                seenThrough is! int ||
                seenThrough < 0 ||
                checkedAt is! int ||
                checkedAt <= 0) {
              continue;
            }
            final validNumbers = numbers.whereType<int>().toList()..sort();
            if (validNumbers.length != numbers.length ||
                validNumbers.any((number) => number < 1) ||
                validNumbers.toSet().length != validNumbers.length ||
                validNumbers.isEmpty) {
              continue;
            }
            cache.followingUpdates[id] = HongguoFollowUpdate(
              episodeNumbers: validNumbers,
              seenThrough: seenThrough,
              checkedAt: checkedAt,
            );
          }
        }
      }
    } on PathNotFoundException {
      // First run.
    } on FormatException {
      // Rebuild corrupt summaries from the next successful request.
    }
    return cache;
  }

  Map<String, Object> toJson() => {
    'version': 1,
    'boards': boards.map((key, board) => MapEntry(key, board.toJson())),
    'remembered': remembered.values.map(_cardJson).toList(),
    'followingUpdates': [
      for (final entry in followingUpdates.entries)
        entry.value.toJson(entry.key),
    ],
  };
}
