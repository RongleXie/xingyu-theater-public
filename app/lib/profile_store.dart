import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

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
  List<UserProfile> _profiles = const [];
  String? _currentId;

  List<UserProfile> get profiles => List.unmodifiable(_profiles);
  UserProfile? get current =>
      _profiles.where((p) => p.id == _currentId).firstOrNull;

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

  Future<void> load() async {
    if (!await _file.exists()) {
      _profiles = const [
        UserProfile(id: 'admin', name: '管理员', administrator: true),
      ];
      _currentId = 'admin';
      await _write();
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
    notifyListeners();
  }

  Future<void> switchTo(String id) async {
    if (!_profiles.any((profile) => profile.id == id))
      throw StateError('用户不存在');
    _currentId = id;
    await _write();
    notifyListeners();
  }

  Future<void> add(UserProfile profile) async {
    if (_profiles.any((item) => item.id == profile.id))
      throw StateError('用户已存在');
    _profiles = [..._profiles, profile];
    await _write();
    notifyListeners();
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
