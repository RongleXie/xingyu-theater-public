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
  HongguoFeed(this._source, this._library)
    : _localOnly = _library.preferences.localOnly;

  final HongguoSource _source;
  final Library _library;
  final _cache = _FeedCache();
  late final Future<void> _restored = _restore();
  Future<void> _writing = Future<void>.value();
  final _pending = <String, Completer<void>>{};
  final _waiting = Queue<String>();
  final _loaded = <String>{};
  final _failed = <String>{};
  final _byId = <String, HongguoCard>{};
  var _active = 0;
  var _disposed = false;
  bool _localOnly;

  bool get localOnly => _localOnly;
  int? updatedAt(String slug) => _cache.boards[slug]?.updatedAt;
  Set<String> get loading => Set.unmodifiable(_pending.keys);
  Set<String> get failed => Set.unmodifiable(_failed);
  Set<String> get loaded => Set.unmodifiable(_loaded);
  List<HongguoCard> get cards => List.unmodifiable(_byId.values);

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
      for (final entry in saved.remembered.entries) {
        _cache.remembered.putIfAbsent(entry.key, () => entry.value);
      }
      _index();
      if (saved.boards.isNotEmpty || saved.remembered.isNotEmpty) {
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
      _cancelPending();
      _loaded.clear();
      _failed.clear();
      notifyListeners();
    } else {
      unawaited(start());
    }
    return _library.savePreferences(localOnly: value);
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
  };
}
