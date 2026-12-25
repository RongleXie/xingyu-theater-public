import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'catalog.dart';

@immutable
class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    this.administrator = false,
    this.sources = const {},
    this.allowDownloads = true,
  });

  final String id;
  final String name;
  final bool administrator;
  final Set<String> sources;
  final bool allowDownloads;

  UserProfile copyWith({
    String? name,
    bool? administrator,
    Set<String>? sources,
    bool? allowDownloads,
  }) => UserProfile(
    id: id,
    name: name ?? this.name,
    administrator: administrator ?? this.administrator,
    sources: sources ?? this.sources,
    allowDownloads: allowDownloads ?? this.allowDownloads,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'administrator': administrator,
    'sources': sources.toList(),
    'allowDownloads': allowDownloads,
  };

  factory UserProfile.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String ||
        !RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(id) ||
        name is! String ||
        name.trim().isEmpty) {
      throw const FormatException('用户资料无效');
    }
    return UserProfile(
      id: id,
      name: name.trim(),
      administrator: json['administrator'] == true,
      sources: json['sources'] is List
          ? Set.unmodifiable((json['sources'] as List).whereType<String>())
          : const {},
      allowDownloads: json['allowDownloads'] != false,
    );
  }
}

typedef _ProfileSnapshot = ({List<UserProfile> profiles, String currentId});

class ProfileStore extends ChangeNotifier {
  ProfileStore(this._file);
  final File _file;
  File get file => _file;
  List<UserProfile> _profiles = const [];
  String? _currentId;
  bool _loaded = false;
  bool _disposed = false;
  String? _migrationBackupName;

  List<UserProfile> get profiles => _profiles;
  bool get isLoaded => _loaded;
  UserProfile? get current =>
      _profiles.where((p) => p.id == _currentId).firstOrNull;
  String? get migrationBackupName => _migrationBackupName;

  bool get canDownload => current?.allowDownloads ?? true;

  bool get canManageUsers => current?.administrator ?? false;

  bool canAccessSource(String sourceId) {
    final profile = current;
    if (profile == null || profile.administrator) return true;
    return profile.sources.contains(sourceId);
  }

  UserProfile? profile(String id) =>
      _profiles.where((item) => item.id == id).firstOrNull;

  File libraryFileFor(String id) => File(
    '${_file.parent.path}${Platform.pathSeparator}profiles${Platform.pathSeparator}$id${Platform.pathSeparator}library.json',
  );

  File get legacyLibraryFile =>
      File('${_file.parent.path}${Platform.pathSeparator}library.json');

  Future<bool> migrateCurrentLibrary() =>
      Library.withLockedFile(_file, () async {
        final latest = await _readLoaded();
        final profile = _actingProfile(latest);
        if (profile?.administrator != true) return false;
        final target = libraryFileFor(profile!.id);
        final legacy = legacyLibraryFile;
        if (await target.exists() || !await legacy.exists()) return false;
        final oldLibrary = Library(legacy, profileFile: _file);
        try {
          final backup = await oldLibrary.loadOrQuarantine();
          final migrated = Library(target, profileFile: _file);
          try {
            final copied = await migrated.migrateFrom(oldLibrary);
            _migrationBackupName = backup;
            return copied;
          } finally {
            migrated.dispose();
          }
        } finally {
          oldLibrary.dispose();
        }
      });

  Future<void> load() => Library.withLockedFile(_file, () async {
    _ProfileSnapshot latest;
    try {
      latest = await _read();
    } on PathNotFoundException {
      latest = const (
        profiles: [UserProfile(id: 'admin', name: '管理员', administrator: true)],
        currentId: 'admin',
      );
      await _write(latest);
    }
    _publish(latest);
  });

  Future<_ProfileSnapshot> _read() async {
    final decoded = jsonDecode(await _file.readAsString());
    if (decoded is! Map ||
        decoded['version'] != 1 ||
        decoded['profiles'] is! List) {
      throw const FormatException('用户资料版本无效');
    }
    final profiles = <UserProfile>[];
    final ids = <String>{};
    for (final item in decoded['profiles'] as List) {
      if (item is! Map<String, Object?>) {
        throw const FormatException('用户资料无效');
      }
      final profile = UserProfile.fromJson(item);
      _validateProfile(profile);
      if (!ids.add(profile.id)) throw const FormatException('用户标识重复');
      profiles.add(profile);
    }
    if (profiles.isEmpty) throw const FormatException('用户资料为空');
    final current = decoded['currentId'];
    return (
      profiles: profiles,
      currentId: current is String && ids.contains(current)
          ? current
          : profiles.first.id,
    );
  }

  Future<_ProfileSnapshot> _readLoaded() {
    if (!_loaded) throw StateError('用户资料尚未加载');
    return _read();
  }

  // The file's currentId is the next launch's default. A switch in another
  // window must never give this window a different user's permissions.
  UserProfile? _actingProfile(_ProfileSnapshot latest) =>
      latest.profiles.where((item) => item.id == _currentId).firstOrNull;

  void _publish(_ProfileSnapshot snapshot) {
    _profiles = List.unmodifiable(snapshot.profiles);
    _currentId = snapshot.currentId;
    _loaded = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> switchTo(String id) => Library.withLockedFile(_file, () async {
    final latest = await _readLoaded();
    if (!latest.profiles.any((profile) => profile.id == id)) {
      throw StateError('用户不存在');
    }
    final selected = (profiles: latest.profiles, currentId: id);
    await _write(selected);
    _publish(selected);
  });

  Future<void> add(UserProfile profile) => _edit(profile, adding: true);
  Future<void> update(UserProfile profile) => _edit(profile, adding: false);

  Future<void> _edit(UserProfile value, {required bool adding}) {
    final previous = profile(value.id);
    final edited = value.copyWith(
      name: value.name.trim(),
      sources: Set.unmodifiable(value.sources),
    );
    return Library.withLockedFile(_file, () async {
      final latest = await _readLoaded();
      final actor = _actingProfile(latest);
      if (actor?.administrator != true) {
        throw StateError(adding ? '只有管理员可以添加用户' : '只有管理员可以修改用户权限');
      }
      _validateProfile(edited);
      final profiles = latest.profiles;
      final index = profiles.indexWhere((item) => item.id == edited.id);
      if (adding) {
        if (index != -1) throw StateError('用户已存在');
        profiles.add(edited);
      } else {
        if (index == -1) throw StateError('用户不存在');
        // Apply only fields changed by this editor to the latest profile.
        profiles[index] = profiles[index].copyWith(
          name: previous?.name == edited.name ? null : edited.name,
          administrator: previous?.administrator == edited.administrator
              ? null
              : edited.administrator,
          sources: setEquals(previous?.sources, edited.sources)
              ? null
              : edited.sources,
          allowDownloads: previous?.allowDownloads == edited.allowDownloads
              ? null
              : edited.allowDownloads,
        );
      }
      await _write(latest);
      _publish((profiles: profiles, currentId: actor!.id));
    });
  }

  void _validateProfile(UserProfile profile) {
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(profile.id) ||
        profile.name.trim().isEmpty ||
        profile.sources.any(
          (source) => !RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$').hasMatch(source),
        )) {
      throw const FormatException('用户资料无效');
    }
  }

  Future<void> _write(_ProfileSnapshot snapshot) async {
    final temp = File('${_file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'version': 1,
        'currentId': snapshot.currentId,
        'profiles': [for (final profile in snapshot.profiles) profile.toJson()],
      }),
      flush: true,
    );
    await temp.rename(_file.path);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
