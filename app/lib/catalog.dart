import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef _Json = Map<String, dynamic>;

_Json _object(Object? value) {
  if (value is _Json) return value;
  throw const FormatException('需要 JSON 对象');
}

List<Object?> _list(Object? value) {
  if (value is List<Object?>) return value;
  throw const FormatException('需要 JSON 数组');
}

String _text(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  throw const FormatException('文本不能为空');
}

String _id(Object? value) {
  if (value is String && RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(value)) {
    return value;
  }
  throw const FormatException('内容标识无效');
}

@immutable
class Episode {
  const Episode._(this.id, this.title, this.asset);

  final String id;
  final String title;
  final String asset;

  factory Episode._parse(_Json data) {
    final asset = _text(data['asset']);
    if (!RegExp(r'^assets/media/[a-zA-Z0-9_-]+\.mp4$').hasMatch(asset)) {
      throw const FormatException('无效的本地样片路径');
    }
    return Episode._(_id(data['id']), _text(data['title']), asset);
  }
}

@immutable
class Drama {
  Drama._(
    this.id,
    this.title,
    this.summary,
    this.genre,
    this._pinyin,
    List<Episode> episodes,
  ) : episodes = List.unmodifiable(episodes);

  final String id;
  final String title;
  final String summary;
  final String genre;
  final List<Episode> episodes;
  final String _pinyin;

  factory Drama._parse(_Json data) {
    final episodes = _list(data['episodes'])
        .map((item) => Episode._parse(_object(item)))
        .toList();
    if (episodes.isEmpty) throw const FormatException('剧集不能为空');
    final pinyin = _text(data['pinyin']).toLowerCase();
    if (!RegExp(r'^[a-z]+( [a-z]+)*$').hasMatch(pinyin)) {
      throw const FormatException('请用空格分隔无声调拼音');
    }
    return Drama._(
      _id(data['id']),
      _text(data['title']),
      _text(data['summary']),
      _text(data['genre']),
      pinyin,
      episodes,
    );
  }

  String get pinyin => _pinyin;
  bool _matches(String query) =>
      title.toLowerCase().contains(query) ||
      genre.contains(query) ||
      _pinyin.replaceAll(' ', '').contains(query) ||
      _pinyin.split(' ').map((word) => word[0]).join().contains(query);
}

@immutable
class Catalog {
  Catalog._(Map<String, Drama> byId, Map<String, List<Drama>> rankings)
    : items = List.unmodifiable(byId.values),
      boards = Map.unmodifiable(rankings);

  final List<Drama> items;
  final Map<String, List<Drama>> boards;

  factory Catalog.parse(String json) {
    final root = _object(jsonDecode(json));
    final byId = <String, Drama>{};
    final episodeIds = <String>{};
    for (final item in _list(root['items'])) {
      final show = Drama._parse(_object(item));
      if (byId.containsKey(show.id)) throw const FormatException('剧目标识重复');
      byId[show.id] = show;
      for (final episode in show.episodes) {
        if (!episodeIds.add(episode.id)) {
          throw const FormatException('剧集标识重复');
        }
      }
    }
    final boards = <String, List<Drama>>{};
    for (final entry in _object(root['boards']).entries) {
      final name = _text(entry.key);
      if (boards.containsKey(name)) throw const FormatException('榜单名称重复');
      final ids = _list(entry.value).map(_id).toList();
      if (ids.isEmpty || ids.toSet().length != ids.length) {
        throw const FormatException('榜单缺少内容或有重复剧目');
      }
      boards[name] = List<Drama>.unmodifiable(
        ids.map(
          (id) => byId[id] ?? (throw const FormatException('榜单指向不存在的剧目')),
        ),
      );
    }
    if (byId.isEmpty || boards.isEmpty) throw const FormatException('片库为空');
    return Catalog._(byId, boards);
  }

  List<Drama> search(String q) {
    final query = q.toLowerCase().replaceAll(RegExp(r"[\s'’]+"), '');
    if (query.isEmpty) return items;
    return items.where((show) => show._matches(query)).toList(growable: false);
  }
}

@immutable
class Preferences {
  const Preferences({
    this.columns = 6,
    this.gap = 31.4,
    this.backdrop = true,
    this.autoNext = false,
  });
  final int columns;
  final double gap;
  final bool backdrop, autoNext;
  factory Preferences.read(Object? raw) {
    if (raw is! _Json) return const Preferences();
    final columns = raw['columns'], gap = raw['gap'];
    return Preferences(
      columns: columns is int && columns >= 4 && columns <= 8 ? columns : 6,
      gap: gap is num && gap >= 8 && gap <= 42 ? gap.toDouble() : 31.4,
      backdrop: raw['backdrop'] != false,
      autoNext: raw['autoNext'] == true,
    );
  }
  Map<String, dynamic> toJson() => {
    'columns': columns,
    'gap': gap,
    'backdrop': backdrop,
    'autoNext': autoNext,
  };
}

class NewerLibraryVersion extends FormatException {
  const NewerLibraryVersion() : super('片库版本较新，请升级应用后再试');
}

/// Queue local writers and lock a separate file across windows so replacing
/// the JSON atomically cannot invalidate the lock.
class Library extends ChangeNotifier {
  Library(this._file);

  final File _file;
  Preferences _preferences = const Preferences();
  Preferences get preferences => _preferences;
  List<String> _history = const [];
  List<String> get history => _history;
  Set<String> _favorites = const {};
  Set<String> _following = const {};
  Set<String> get following => _following;
  Set<String> _reserved = const {};
  Map<String, int> _progress = const {};
  static final _queues = <String, Future<void>>{};
  bool _disposed = false;

  Set<String> get favorites => _favorites;
  Set<String> get reserved => _reserved;
  Map<String, int> get progress => _progress;

  Future<void> _enqueue(Future<void> Function() run) {
    final key = _file.absolute.path;
    final next = (_queues[key] ?? Future<void>.value()).then((_) => run());
    final tail = next.catchError((Object _) {});
    _queues[key] = tail;
    return next.whenComplete(() {
      if (identical(_queues[key], tail)) _queues.remove(key);
    });
  }

  Future<void> load() => _enqueue(_read);
  Future<void> _read() async {
    if (!await _file.exists()) return;
    final data = _object(jsonDecode(await _file.readAsString()));
    final legacy = !data.containsKey('version');
    if (!legacy && data['version'] != 1) {
      if (data['version'] is int && (data['version'] as int) > 1) {
        throw const NewerLibraryVersion();
      }
      throw const FormatException('不支持的个人片库版本');
    }
    final favorites = _list(data['favorites']).map(_id).toSet();
    final reserved = legacy && !data.containsKey('reserved')
        ? <String>{}
        : _list(data['reserved']).map(_id).toSet();
    final progress = <String, int>{};
    for (final entry in _object(data['progress']).entries) {
      final seconds = entry.value;
      if (seconds is! int || seconds < 0) {
        throw const FormatException('进度应为非负整数秒');
      }
      progress[_id(entry.key)] = seconds;
    }
    final following = _list(data['following'] ?? []).map(_id).toSet();
    _preferences = Preferences.read(data['preferences']);
    final history = data['history'];
    if (history is List) {
      _history = List.unmodifiable(
        history
            .whereType<String>()
            .where((q) => q.isNotEmpty && q.length <= 100)
            .toSet()
            .take(8),
      );
    }
    _publish(favorites, reserved, progress, following);
  }

  void _publish(
    Set<String> favorites,
    Set<String> reserved,
    Map<String, int> progress,
    Set<String> following,
  ) {
    _following = Set.unmodifiable(following);
    _favorites = Set.unmodifiable(favorites);
    _reserved = Set.unmodifiable(reserved);
    _progress = Map.unmodifiable(progress);
    if (!_disposed) notifyListeners();
  }

  Future<void> _save({
    Preferences? preferences,
    String? query,
    String? follow,
    String? favorite,
    String? reservation,
    String? episode,
    int? seconds,
  }) => _enqueue(() async {
    await _file.parent.create(recursive: true);
    final lock = await File('${_file.path}.lock').open(mode: FileMode.append);
    final latest = Library(_file);
    try {
      await lock.lock(FileLock.blockingExclusive);
      await latest._read();
      final history = query == null
          ? latest.history
          : query.isEmpty
          ? <String>[]
          : [
              query,
              ...latest.history.where((q) => q != query),
            ].take(8).toList();
      final following = {...latest.following};
      if (follow != null && !following.remove(follow)) following.add(follow);
      final favorites = {...latest.favorites};
      final reserved = {...latest.reserved};
      final progress = {...latest.progress};
      if (favorite != null && !favorites.remove(favorite)) {
        favorites.add(favorite);
      }
      if (reservation != null && !reserved.remove(reservation)) {
        reserved.add(reservation);
      }
      if (episode != null && seconds != null) {
        if (progress.keys.lastOrNull == episode &&
            progress[episode] == seconds) {
          return;
        }
        progress.remove(episode);
        progress[episode] = seconds;
      }
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'version': 1,
          'preferences': (preferences ?? latest.preferences).toJson(),
          'history': history,
          'following': following.toList(),
          'favorites': favorites.toList(),
          'reserved': reserved.toList(),
          'progress': progress,
        }),
        flush: true,
      );
      await temp.rename(_file.path);
      _history = List.unmodifiable(history);
      _preferences = preferences ?? latest.preferences;
      _publish(favorites, reserved, progress, following);
    } finally {
      latest.dispose();
      await lock.close();
    }
  });

  Future<void> savePreferences(Preferences value) => _save(preferences: value);
  Future<void> clearHistory() => _save(query: '');
  Future<void> remember(String text) {
    final query = text.trim();
    if (query.isEmpty || query.length > 100) return Future.value();
    return _save(query: query);
  }

  Future<void> toggleFollowing(String id) => _save(follow: _id(id));
  Future<void> toggleFavorite(String id) => _save(favorite: _id(id));
  Future<void> toggleReservation(String id) => _save(reservation: _id(id));

  Future<void> saveProgress(String episodeId, int seconds) {
    if (seconds < 0) throw RangeError.value(seconds, 'seconds');
    return _save(episode: _id(episodeId), seconds: seconds);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
