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
          ? {
              for (final item in json['sources'] as List)
                if (item is String) item,
            }
          : const {},
      allowDownloads: json['allowDownloads'] != false,
    );
  }
}

class ProfileStore extends ChangeNotifier {
  ProfileStore(this._file);
  final File _file;
  File get file => _file;
  List<UserProfile> _profiles = const [];
  String? _currentId;
  bool _loaded = false;
  String? _migrationBackupName;

  List<UserProfile> get profiles => List.unmodifiable(_profiles);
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
    _file.parent.path +
        Platform.pathSeparator +
        'profiles' +
        Platform.pathSeparator +
        id +
        Platform.pathSeparator +
        'library.json',
  );

  File get legacyLibraryFile =>
      File(_file.parent.path + Platform.pathSeparator + 'library.json');

  Future<bool> migrateCurrentLibrary() async {
    if (!_loaded) throw StateError('用户资料尚未加载');
    final profile = current;
    if (profile?.administrator != true) return false;
    final target = libraryFileFor(profile!.id);
    final legacy = legacyLibraryFile;
    if (await target.exists() || !await legacy.exists()) return false;
    final oldLibrary = Library(legacy, profileFile: _file);
    try {
      _migrationBackupName = await oldLibrary.loadOrQuarantine();
      final snapshot = await oldLibrary.exportJson();
      final migrated = Library(target, profileFile: _file);
      try {
        await migrated.importJson(snapshot);
      } finally {
        migrated.dispose();
      }
    } finally {
      oldLibrary.dispose();
    }
    return true;
  }

  Future<void> load() async {
    if (!await _file.exists()) {
      _profiles = const [
        UserProfile(id: 'admin', name: '管理员', administrator: true),
      ];
      _currentId = 'admin';
      await _write();
      _loaded = true;
      notifyListeners();
      return;
    }
    final decoded = jsonDecode(await _file.readAsString());
    if (decoded is! Map ||
        decoded['version'] != 1 ||
        decoded['profiles'] is! List) {
      throw const FormatException('用户资料版本无效');
    }
    _profiles = [
      for (final item in decoded['profiles'] as List)
        if (item is Map) UserProfile.fromJson(Map<String, Object?>.from(item)),
    ];
    if (_profiles.isEmpty) throw const FormatException('用户资料为空');
    final current = decoded['currentId'];
    _currentId = current is String && _profiles.any((p) => p.id == current)
        ? current
        : _profiles.first.id;
    _loaded = true;
    notifyListeners();
  }

  Future<void> switchTo(String id) async {
    if (!_loaded) throw StateError('用户资料尚未加载');
    if (!_profiles.any((profile) => profile.id == id))
      throw StateError('用户不存在');
    _currentId = id;
    await _write();
    notifyListeners();
  }

  Future<void> add(UserProfile profile) async {
    if (current?.administrator != true) {
      throw StateError('只有管理员可以添加用户');
    }
    _validateProfile(profile);
    if (_profiles.any((item) => item.id == profile.id))
      throw StateError('用户已存在');
    _profiles = [..._profiles, profile];
    await _write();
    notifyListeners();
  }

  Future<void> update(UserProfile profile) async {
    if (current?.administrator != true) {
      throw StateError('只有管理员可以修改用户权限');
    }
    _validateProfile(profile);
    if (!_profiles.any((item) => item.id == profile.id)) {
      throw StateError('用户不存在');
    }
    _profiles = [
      for (final item in _profiles) item.id == profile.id ? profile : item,
    ];
    await _write();
    notifyListeners();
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

  Future<void> _write() async {
    await _file.parent.create(recursive: true);
    final temp = File(_file.path + '.tmp');
    await temp.writeAsString(
      jsonEncode({
        'version': 1,
        'currentId': _currentId,
        'profiles': [for (final profile in _profiles) profile.toJson()],
      }),
      flush: true,
    );
    await temp.rename(_file.path);
  }
}
