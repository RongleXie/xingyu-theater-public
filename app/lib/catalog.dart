import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'media.dart';
import 'proxy_settings.dart';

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
class Episode implements EpisodeLike {
  const Episode._(
    this.id,
    this.title,
    this.asset, [
    this.remoteId,
    this.originalTitle,
    this.sourceUrl,
    this.mediaCandidates = const [],
    this.sourceId = '',
  ]);

  factory Episode.online({
    required String id,
    required String title,
    required String remoteId,
    String? originalTitle,
    Uri? sourceUrl,
    List<MediaCandidate> mediaCandidates = const [],
    String sourceId = '',
  }) => Episode._(
    _id(id),
    _text(title),
    '',
    _text(remoteId),
    _text(originalTitle ?? title),
    sourceUrl,
    mediaCandidates,
    sourceId,
  );

  @override
  final String id;
  final String title;
  @override
  final String asset;
  final String? remoteId;
  final String? originalTitle;
  final Uri? sourceUrl;
  @override
  final List<MediaCandidate> mediaCandidates;
  @override
  final String sourceId;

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
    List<Episode> episodes, [
    this.posterUrl,
    this.sourceId = '',
    this.seasonId = '1',
    this.metadata = const {},
    List<PlayLine> rawPlayLines = const [],
    List<DramaSeason> rawSeasons = const [],
  ]) : episodes = List.unmodifiable(episodes),
       playLines = List.unmodifiable(rawPlayLines),
       seasons = List.unmodifiable(rawSeasons);

  factory Drama.online({
    required String id,
    required String title,
    required String summary,
    required String genre,
    required String pinyin,
    required List<Episode> episodes,
    Uri? posterUrl,
    String sourceId = 'blender',
    String seasonId = '1',
    Map<String, Object?> metadata = const {},
    List<PlayLine> playLines = const [],
    List<DramaSeason> seasons = const [],
  }) {
    if (episodes.isEmpty || episodes.any((e) => e.remoteId == null)) {
      throw const FormatException('在线合集需要在线剧集');
    }
    return Drama._(
      _id(id),
      _text(title),
      _text(summary),
      _text(genre),
      _text(pinyin).toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
      episodes,
      posterUrl,
      sourceId,
      seasonId,
      metadata,
      playLines,
      seasons,
    );
  }

  /// A download supplies display metadata only. The player receives the
  /// separately verified file, never an asset path or a network fallback.
  factory Drama.downloaded({
    required String id,
    required String title,
    required String episodeId,
    required String episodeTitle,
    String sourceId = '',
  }) {
    final name = _text(title);
    final episode = Episode._(
      _id(episodeId),
      _text(episodeTitle),
      '',
      null,
      null,
      null,
      const [],
      sourceId,
    );
    return Drama._(
      _id(id),
      name,
      episode.title,
      '离线下载',
      name.toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
      [episode],
      null,
      sourceId,
    );
  }

  final String id;
  final String title;
  final String summary;
  final String genre;
  final List<Episode> episodes;
  final Uri? posterUrl;
  final String sourceId;
  final String seasonId;
  final Map<String, Object?> metadata;
  final List<PlayLine> playLines;
  final List<DramaSeason> seasons;
  bool get isOnline => episodes.first.remoteId != null;
  final String _pinyin;

  Drama forSeason(DramaSeason season) {
    final selected = season.episodes.whereType<Episode>().toList();
    if (season.upcoming || selected.isEmpty) {
      throw StateError('该分季没有可播放的剧集');
    }
    return Drama._(
      id,
      title,
      summary,
      genre,
      _pinyin,
      selected,
      posterUrl,
      sourceId,
      season.id,
      metadata,
      playLines,
      seasons,
    );
  }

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
      _normalize(title).contains(query) ||
      _normalize(genre).contains(query) ||
      (isOnline &&
          episodes.any(
            (e) =>
                _normalize(e.title).contains(query) ||
                _normalize(e.originalTitle!).contains(query),
          )) ||
      _pinyin.replaceAll(' ', '').contains(query) ||
      _pinyin.split(' ').map((word) => word[0]).join().contains(query);
}

String _normalize(String s) =>
    s.toLowerCase().replaceAll(RegExp(r"[\s'’]+"), '');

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

  /// Replace the previous online snapshot, retaining offline order and rankings.
  Catalog mergeOnline(List<Drama> online) {
    final shows = {
      for (final d in items)
        if (!d.isOnline) d.id: d,
    };
    final ids = {
      for (final d in shows.values)
        for (final e in d.episodes) e.id,
    };
    for (final d in online) {
      if (!d.isOnline || shows.containsKey(d.id)) {
        throw const FormatException('在线合集无效或标识重复');
      }
      for (final e in d.episodes) {
        if (!ids.add(e.id)) throw const FormatException('剧集标识重复');
      }
      shows[d.id] = d;
    }
    return Catalog._(shows, boards);
  }

  List<Drama> search(String q) {
    final query = _normalize(q);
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
    this.localOnly = false,
    this.introSkipSeconds = 0,
    this.outroSkipSeconds = 0,
    this.hongguoRank = '',
    this.hongguoQuery = '',
    this.hongguoAllRanks = false,
    this.proxySettings = const ProxySettings(),
  });
  final int columns;
  final double gap;
  final bool backdrop, autoNext, localOnly;
  final int introSkipSeconds, outroSkipSeconds;
  final String hongguoRank, hongguoQuery;
  final bool hongguoAllRanks;
  final ProxySettings proxySettings;
  factory Preferences.read(Object? value, {ProxySettings? localProxy}) {
    final raw = value is _Json ? value : const <String, dynamic>{};
    final columns = raw['columns'], gap = raw['gap'];
    const ranks = {
      'hot-real-drama',
      'hot-drama',
      'hot-comic-drama',
      'hot-ai-drama',
      'new-drama',
      'hot-search-drama',
      'must-watch-drama',
      'followed-drama',
    };
    final rawRank = raw['hongguoRank'];
    final rawQuery = raw['hongguoQuery'];
    return Preferences(
      columns: columns is int && columns >= 4 && columns <= 8 ? columns : 6,
      gap: gap is num && gap >= 8 && gap <= 42 ? gap.toDouble() : 31.4,
      backdrop: raw['backdrop'] != false,
      autoNext: raw['autoNext'] == true,
      localOnly: raw['localOnly'] == true,
      introSkipSeconds: raw['introSkipSeconds'] is int
          ? (raw['introSkipSeconds'] as int).clamp(0, 600).toInt()
          : 0,
      outroSkipSeconds: raw['outroSkipSeconds'] is int
          ? (raw['outroSkipSeconds'] as int).clamp(0, 600).toInt()
          : 0,
      hongguoRank: rawRank is String && ranks.contains(rawRank) ? rawRank : '',
      hongguoQuery: rawQuery is String && rawQuery.trim().length <= 100
          ? rawQuery.trim()
          : '',
      hongguoAllRanks: raw['hongguoAllRanks'] == true,
      proxySettings: localProxy ?? ProxySettings.fromJson(raw['proxy']),
    );
  }
  Map<String, dynamic> toJson({bool includeProxySettings = true}) => {
    'columns': columns,
    'gap': gap,
    'backdrop': backdrop,
    'autoNext': autoNext,
    if (localOnly) 'localOnly': true,
    if (introSkipSeconds > 0) 'introSkipSeconds': introSkipSeconds,
    if (outroSkipSeconds > 0) 'outroSkipSeconds': outroSkipSeconds,
    if (hongguoRank.isNotEmpty) 'hongguoRank': hongguoRank,
    if (hongguoQuery.isNotEmpty) 'hongguoQuery': hongguoQuery,
    if (hongguoAllRanks) 'hongguoAllRanks': true,
    if (includeProxySettings && !proxySettings.isDefault)
      'proxy': proxySettings.toJson(),
  };
}

class NewerLibraryVersion extends FormatException {
  const NewerLibraryVersion() : super('片库版本较新，请升级应用后再试');
}

enum _LibraryOperation {
  directory('创建片库目录'),
  open('打开片库锁文件'),
  lock('获取片库锁'),
  close('关闭片库锁文件'),
  read('读取个人片库'),
  write('写入片库临时文件'),
  replace('替换个人片库'),
  quarantine('备份损坏片库');

  const _LibraryOperation(this.label);
  final String label;

  Future<T> run<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on FileSystemException catch (error) {
      throw _LibraryFailure(this, error);
    }
  }
}

class _LibraryFailure extends FileSystemException {
  _LibraryFailure(this.operation, FileSystemException error)
    : super(operation.label, error.path, error.osError);

  final _LibraryOperation operation;
}

bool _isContention(FileSystemException error) {
  final code = error.osError?.errorCode;
  if (Platform.isWindows) return code == 32 || code == 33;
  // POSIX record locks may report EACCES or EAGAIN on contention.
  return error is _LibraryFailure &&
      error.operation == _LibraryOperation.lock &&
      (code == 13 || code == (Platform.isMacOS || Platform.isIOS ? 35 : 11));
}

/// Paths and the OS message can contain private data. Only show known labels.
String libraryFailureMessage(FileSystemException error) {
  final stage = error is _LibraryFailure ? error.operation.label : '访问个人片库';
  final code = error.osError?.errorCode;
  final denied = Platform.isWindows ? code == 5 : code == 13 || code == 1;
  final reason = _isContention(error)
      ? '，文件被占用'
      : denied
      ? '，访问被拒绝'
      : '';
  final detail = code == null || code < 0 ? '' : '（系统错误 $code）';
  return '$stage失败$reason$detail';
}

@immutable
class ProgressSession {
  const ProgressSession({required this.revision, required this.seconds});

  final int revision;
  final int seconds;
}

class ProgressSessionCancelled implements Exception {
  const ProgressSessionCancelled();
}

class _LibrarySnapshot {
  _LibrarySnapshot({
    required this.version,
    required this.preferences,
    required this.history,
    required this.following,
    required this.favorites,
    required this.reserved,
    required this.progress,
    required this.progressSessionSequence,
    required this.progressSessionOwners,
  });

  factory _LibrarySnapshot.empty() => _LibrarySnapshot(
    version: 2,
    preferences: const Preferences(),
    history: [],
    following: {},
    favorites: {},
    reserved: {},
    progress: {},
    progressSessionSequence: 0,
    progressSessionOwners: {},
  );

  final int version;
  Preferences preferences;
  List<String> history;
  Set<String> following;
  Set<String> favorites;
  Set<String> reserved;
  Map<String, int> progress;
  int progressSessionSequence;
  Map<String, int> progressSessionOwners;

  Map<String, Object?> toJson({bool portable = false}) => {
    'version': 2,
    'preferences': preferences.toJson(includeProxySettings: !portable),
    'history': history,
    'following': following.toList(),
    'favorites': favorites.toList(),
    'reserved': reserved.toList(),
    'progress': progress,
    if (!portable) 'progressSessionSequence': progressSessionSequence,
    if (!portable) 'progressSessionOwners': progressSessionOwners,
  };
}

/// Queue operations by absolute path and lock a separate file across windows
/// so replacing the JSON atomically cannot invalidate the lock.
class Library extends ChangeNotifier {
  Library(File file, {this._profileFile}) : _file = file, _session = null;

  final File? _profileFile;

  /// Deliberately has no disk path, even if storage recovers later.
  Library._sessionOnly(_LibrarySnapshot snapshot)
    : _file = null,
      _profileFile = null,
      _session = snapshot {
    _publishSnapshot(snapshot);
  }

  /// A lock may be unwritable even when the last atomic snapshot is readable.
  /// Read once without moving or modifying anything, then detach from disk.
  static Future<Library> temporary({Library? source}) async {
    if (source != null) {
      try {
        return Library._sessionOnly(await source._readSnapshot());
      } on FileSystemException {
        // The profile itself is inaccessible.
      } on FormatException {
        // Without a lock we must leave incompatible or damaged data in place.
      }
    }
    return Library._sessionOnly(_LibrarySnapshot.empty());
  }

  final File? _file;
  final _LibrarySnapshot? _session;
  Preferences _preferences = const Preferences();
  Preferences get preferences => _preferences;
  List<String> _history = const [];
  List<String> get history => _history;
  Set<String> _favorites = const {};
  Set<String> _following = const {};
  Set<String> get following => _following;
  Set<String> _reserved = const {};
  Map<String, int> _progress = const {};
  static final _queues = <Object, Future<void>>{};
  bool _disposed = false;

  Set<String> get favorites => _favorites;
  Set<String> get reserved => _reserved;
  Map<String, int> get progress => _progress;

  String get _absolutePath => _file!.absolute.path;

  Future<T> _enqueue<T>(Future<T> Function() run) =>
      _enqueueFor(_session ?? _absolutePath, run);

  static Future<T> _enqueueFor<T>(Object key, Future<T> Function() run) {
    final next = (_queues[key] ?? Future<void>.value()).then((_) => run());
    final tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _queues[key] = tail;
    return next.whenComplete(() {
      if (identical(_queues[key], tail)) _queues.remove(key);
    });
  }

  /// Wait for already queued work. Its callers handle individual save errors.
  Future<void> flush() =>
      _queues[_session ?? _absolutePath] ?? Future<void>.value();

  static Future<RandomAccessFile> _acquireLock(String path) async {
    final file = File('$path.lock');
    // A timeout on a blocking OS lock would leave a pending acquisition.
    // Share one retry budget across opening and acquiring every lock range.
    var retries = 0;
    Future<RandomAccessFile> acquire(
      _LibraryOperation stage,
      Future<RandomAccessFile> Function() operation,
    ) async {
      while (true) {
        try {
          return await stage.run(operation);
        } on _LibraryFailure catch (error) {
          if (!_isContention(error) || retries >= 20) rethrow;
          retries++;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    }

    final handle = await acquire(
      _LibraryOperation.open,
      () => file.open(mode: FileMode.append),
    );
    try {
      if (Platform.isWindows) {
        // Reserve the next turn on byte 1 while waiting for byte 0. Otherwise
        // the current writer can repeatedly reacquire between our polls.
        // Both ranges conflict with older versions' whole-file locks.
        await acquire(
          _LibraryOperation.lock,
          () => handle.lock(FileLock.exclusive, 1, 2),
        );
        await acquire(
          _LibraryOperation.lock,
          () => handle.lock(FileLock.exclusive, 0, 1),
        );
        await _LibraryOperation.lock.run(() => handle.unlock(1, 2));
      } else {
        await acquire(
          _LibraryOperation.lock,
          () => handle.lock(FileLock.exclusive),
        );
      }
      return handle;
    } catch (_) {
      await _LibraryOperation.close.run(handle.close);
      rethrow;
    }
  }

  /// Profile metadata and sidecars use the same queue and lock retry policy
  /// as libraries, with a distinct key and sibling lock for each file.
  static Future<T> withLockedFile<T>(File target, Future<T> Function() action) {
    final file = target.absolute;
    return _enqueueFor(file.path, () => _withDiskLock(file, action));
  }

  Future<T> _withFileLock<T>(Future<T> Function() action) =>
      _session != null ? action() : _withDiskLock(File(_absolutePath), action);

  static Future<T> _withDiskLock<T>(
    File file,
    Future<T> Function() action,
  ) async {
    await _LibraryOperation.directory.run(
      () => file.parent.create(recursive: true),
    );
    final lock = await _acquireLock(file.path);
    try {
      return await action();
    } finally {
      await _LibraryOperation.close.run(lock.close);
    }
  }

  File? get hongguoCacheFile =>
      _file == null ? null : File('$_absolutePath.hongguo.json');

  File? get downloadsFile =>
      _file == null ? null : File('$_absolutePath.downloads.json');

  File? get profilesFile => _file == null
      ? null
      : (_profileFile ?? File('$_absolutePath.profiles.json'));

  File? get crashEvidenceFile =>
      _file == null ? null : File('$_absolutePath.crash.json');

  File? updatePackageFile(String version) {
    if (_file == null || !RegExp(r'^[0-9A-Za-z._-]+$').hasMatch(version)) {
      return null;
    }
    final root = Directory(
      '${_file.parent.path}${Platform.pathSeparator}updates',
    );
    return File('${root.path}${Platform.pathSeparator}xingyu-$version.package');
  }

  /// Cache updates across windows share a queue and lock separate from the
  /// profile. A temporary library never has a disk cache.
  Future<void> updateHongguoCache(Future<void> Function(File) update) {
    final file = hongguoCacheFile;
    if (file == null) return Future<void>.value();
    return withLockedFile(file, () => update(file));
  }

  Future<_LibrarySnapshot> _readSnapshot() async {
    if (_session case final snapshot?) return snapshot;
    final file = File(_absolutePath);
    late final List<int> bytes;
    try {
      bytes = await file.readAsBytes();
    } on PathNotFoundException {
      return _LibrarySnapshot.empty();
    } on FileSystemException catch (error) {
      throw _LibraryFailure(_LibraryOperation.read, error);
    }
    return _decodeSnapshot(_object(jsonDecode(utf8.decode(bytes))));
  }

  /// Imported state never chooses a proxy, claims a playback session, or
  /// changes the destination's high-water mark for session revisions.
  static _LibrarySnapshot _decodeSnapshot(
    _Json data, {
    _LibrarySnapshot? destination,
  }) {
    final version = data.containsKey('version') ? data['version'] : 0;
    if (version is! int) throw const FormatException('不支持的个人片库版本');
    if (version > 2) throw const NewerLibraryVersion();
    if (data.containsKey('version') && version < 1) {
      throw const FormatException('不支持的个人片库版本');
    }
    final legacy = version == 0;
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
    final history = data['history'];
    final parsedHistory = history is List
        ? history
              .whereType<String>()
              .where((query) => query.isNotEmpty && query.length <= 100)
              .toSet()
              .take(8)
              .toList()
        : <String>[];
    var sequence = destination?.progressSessionSequence ?? 0;
    final owners = <String, int>{};
    if (version == 2 && destination == null) {
      final rawSequence = data['progressSessionSequence'];
      if (rawSequence is! int || rawSequence < 0) {
        throw const FormatException('播放会话序号无效');
      }
      sequence = rawSequence;
      for (final entry in _object(data['progressSessionOwners']).entries) {
        final id = _id(entry.key);
        final owner = entry.value;
        if (owner is! int || owner <= 0 || owner > sequence) {
          throw const FormatException('播放会话归属无效');
        }
        owners[id] = owner;
      }
    }
    return _LibrarySnapshot(
      version: version,
      preferences: Preferences.read(
        data['preferences'],
        localProxy: destination?.preferences.proxySettings,
      ),
      history: parsedHistory,
      following: following,
      favorites: favorites,
      reserved: reserved,
      progress: progress,
      progressSessionSequence: sequence,
      progressSessionOwners: owners,
    );
  }

  void _publishSnapshot(_LibrarySnapshot snapshot) {
    _preferences = snapshot.preferences;
    _history = List.unmodifiable(snapshot.history);
    _following = Set.unmodifiable(snapshot.following);
    _favorites = Set.unmodifiable(snapshot.favorites);
    _reserved = Set.unmodifiable(snapshot.reserved);
    _progress = Map.unmodifiable(snapshot.progress);
    if (!_disposed) notifyListeners();
  }

  Future<void> _writeSnapshot(
    _LibrarySnapshot snapshot, {
    bool Function()? isCurrent,
  }) async {
    if (_session != null) return;
    final temp = File('$_absolutePath.tmp');
    await _LibraryOperation.write.run(
      () => temp.writeAsString(jsonEncode(snapshot.toJson()), flush: true),
    );
    // The selection can change during the flush. Rename commits the new owner.
    if (isCurrent != null && !isCurrent()) {
      await _LibraryOperation.write.run(temp.delete);
      throw const ProgressSessionCancelled();
    }
    await _LibraryOperation.replace.run(() => temp.rename(_absolutePath));
  }

  Future<void> load() => _enqueue(
    () => _withFileLock(() async => _publishSnapshot(await _readSnapshot())),
  );

  /// Export only user state. Download files and transient playback handles are
  /// intentionally excluded so the result remains portable JSON.
  Future<String> exportJson() => _enqueue(
    () => _withFileLock(
      () async => jsonEncode((await _readSnapshot()).toJson(portable: true)),
    ),
  );

  /// Validate a complete import before replacing the current snapshot. The
  /// current file is untouched when JSON or any nested field is invalid.
  Future<void> importJson(String json) => _enqueue(
    () => _withFileLock(() async {
      if (_session != null) {
        throw StateError('临时片库不能导入到磁盘');
      }
      final snapshot = _decodeSnapshot(
        _object(jsonDecode(json)),
        destination: await _readSnapshot(),
      );
      await _writeSnapshot(snapshot);
      _publishSnapshot(snapshot);
    }),
  );

  /// A one-time move to the administrator's local directory retains proxy
  /// settings without putting credentials into the portable backup format.
  Future<bool> migrateFrom(Library legacy) async {
    if (_file == null || legacy._file == null) {
      throw StateError('临时片库不能迁移');
    }
    final snapshot = await legacy._enqueue(
      () => legacy._withFileLock(legacy._readSnapshot),
    );
    return _enqueue(
      () => _withFileLock(() async {
        if (await _file.exists()) return false;
        snapshot.progressSessionOwners.clear();
        await _writeSnapshot(snapshot);
        _publishSnapshot(snapshot);
        return true;
      }),
    );
  }

  /// Only at startup, keep the same lock from diagnosis through quarantine.
  /// A second window may otherwise replace the damaged file before the rename.
  /// Return only the backup filename so the UI never exposes a profile path.
  Future<String?> loadOrQuarantine() => _enqueue(
    () => _withFileLock(() async {
      late final _LibrarySnapshot snapshot;
      String? backupName;
      try {
        snapshot = await _readSnapshot();
      } on NewerLibraryVersion {
        rethrow;
      } on FormatException {
        final base =
            '$_absolutePath.invalid-${DateTime.now().microsecondsSinceEpoch}';
        var backup = base;
        var suffix = 0;
        while (await FileSystemEntity.type(backup, followLinks: false) !=
            FileSystemEntityType.notFound) {
          backup = '$base-${++suffix}';
        }
        final saved = await _LibraryOperation.quarantine.run(
          () => File(_absolutePath).rename(backup),
        );
        backupName = saved.uri.pathSegments.last;
        snapshot = _LibrarySnapshot.empty();
      }
      _publishSnapshot(snapshot);
      return backupName;
    }),
  );

  Future<void> _save({
    Preferences Function(Preferences)? preferences,
    String? query,
    String? follow,
    bool? followSelected,
    String? favorite,
    bool? favoriteSelected,
    String? reservation,
    bool? reservationSelected,
    String? episode,
    int? seconds,
  }) => _enqueue(
    () => _withFileLock(() async {
      final latest = await _readSnapshot();
      var changed = latest.version < 2;
      if (preferences != null) {
        latest.preferences = preferences(latest.preferences);
        changed = true;
      }
      if (query != null) {
        latest.history = query.isEmpty
            ? <String>[]
            : [
                query,
                ...latest.history.where((item) => item != query),
              ].take(8).toList();
        changed = true;
      }
      changed =
          _setMembership(latest.following, follow, followSelected) || changed;
      changed =
          _setMembership(latest.favorites, favorite, favoriteSelected) ||
          changed;
      changed =
          _setMembership(latest.reserved, reservation, reservationSelected) ||
          changed;
      if (episode != null &&
          seconds != null &&
          (latest.progress.keys.lastOrNull != episode ||
              latest.progress[episode] != seconds)) {
        latest.progress.remove(episode);
        latest.progress[episode] = seconds;
        changed = true;
      }
      if (changed) {
        await _writeSnapshot(latest);
      }
      _publishSnapshot(latest);
    }),
  );

  static bool _setMembership(Set<String> values, String? id, bool? selected) {
    if (id == null) return false;
    if (selected == null) {
      if (!values.remove(id)) values.add(id);
      return true;
    }
    return selected ? values.add(id) : values.remove(id);
  }

  Future<void> savePreferences({
    int? columns,
    double? gap,
    bool? backdrop,
    bool? autoNext,
    bool? localOnly,
    int? introSkipSeconds,
    int? outroSkipSeconds,
    String? hongguoRank,
    String? hongguoQuery,
    bool? hongguoAllRanks,
    ProxySettings? proxySettings,
  }) => _save(
    preferences: (latest) => Preferences(
      columns: columns ?? latest.columns,
      gap: gap ?? latest.gap,
      backdrop: backdrop ?? latest.backdrop,
      autoNext: autoNext ?? latest.autoNext,
      localOnly: localOnly ?? latest.localOnly,
      introSkipSeconds: introSkipSeconds ?? latest.introSkipSeconds,
      outroSkipSeconds: outroSkipSeconds ?? latest.outroSkipSeconds,
      hongguoRank: hongguoRank ?? latest.hongguoRank,
      hongguoQuery: hongguoQuery ?? latest.hongguoQuery,
      hongguoAllRanks: hongguoAllRanks ?? latest.hongguoAllRanks,
      proxySettings: proxySettings ?? latest.proxySettings,
    ),
  );

  Future<void> clearHistory() => _save(query: '');
  Future<void> remember(String text) {
    final query = text.trim();
    if (query.isEmpty || query.length > 100) return Future.value();
    return _save(query: query);
  }

  Future<void> toggleFollowing(String id) => _save(follow: _id(id));
  Future<void> toggleFavorite(String id) => _save(favorite: _id(id));
  Future<void> toggleReservation(String id) => _save(reservation: _id(id));
  Future<void> setFollowing(String id, bool selected) =>
      _save(follow: _id(id), followSelected: selected);
  Future<void> setFavorite(String id, bool selected) =>
      _save(favorite: _id(id), favoriteSelected: selected);
  Future<void> setReservation(String id, bool selected) =>
      _save(reservation: _id(id), reservationSelected: selected);

  Future<void> saveProgress(String episodeId, int seconds) {
    if (seconds < 0) throw RangeError.value(seconds, 'seconds');
    return _save(episode: _id(episodeId), seconds: seconds);
  }

  Future<ProgressSession> beginProgressSession(
    String episodeId, {
    bool Function()? isCurrent,
    bool resetProgress = false,
  }) {
    final id = _id(episodeId);
    return _enqueue(
      () => _withFileLock(() async {
        final latest = await _readSnapshot();
        if (isCurrent != null && !isCurrent()) {
          throw const ProgressSessionCancelled();
        }
        if (latest.progressSessionSequence == 0x7fffffffffffffff) {
          throw StateError('播放会话序号已达上限');
        }
        latest.progressSessionSequence++;
        latest.progressSessionOwners[id] = latest.progressSessionSequence;
        if (resetProgress) {
          latest.progress.remove(id);
        } else if (latest.progress.containsKey(id)) {
          final seconds = latest.progress.remove(id)!;
          latest.progress[id] = seconds;
        }
        await _writeSnapshot(latest, isCurrent: isCurrent);
        _publishSnapshot(latest);
        return ProgressSession(
          revision: latest.progressSessionSequence,
          seconds: latest.progress[id] ?? 0,
        );
      }),
    );
  }

  Future<bool> saveProgressForSession(
    String episodeId,
    int seconds,
    int revision, {
    bool preserveOrder = false,
  }) {
    if (seconds < 0) throw RangeError.value(seconds, 'seconds');
    if (revision <= 0) throw RangeError.value(revision, 'revision');
    final id = _id(episodeId);
    return _enqueue(
      () => _withFileLock(() async {
        final latest = await _readSnapshot();
        if (latest.progressSessionOwners[id] != revision) {
          _publishSnapshot(latest);
          return false;
        }
        if (!preserveOrder &&
            (latest.progress.keys.lastOrNull != id ||
                latest.progress[id] != seconds)) {
          latest.progress.remove(id);
          latest.progress[id] = seconds;
          await _writeSnapshot(latest);
        } else if (latest.progress[id] != seconds) {
          latest.progress[id] = seconds;
          await _writeSnapshot(latest);
        }
        _publishSnapshot(latest);
        return true;
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
