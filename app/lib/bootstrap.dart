part of 'main.dart';

class _Bootstrap extends StatefulWidget {
  const _Bootstrap(
    this.libraryFile,
    this.profilesFile, {
    required this.localOnly,
    this.buildIdentityBundle,
  });
  final File? libraryFile;
  final File? profilesFile;
  final bool localOnly;
  final AssetBundle? buildIdentityBundle;
  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  String stage = '读取剧目';
  String? storageNotice;
  ProfileStore? _profiles;
  BuildIdentity buildIdentity = const BuildIdentity.unknown();

  Future<Directory> supportDirectory() async {
    if (Platform.isWindows) {
      final roaming = Platform.environment['APPDATA'];
      if (roaming != null && roaming.isNotEmpty) {
        return Directory.fromUri(
          Directory(roaming).uri.resolve('studio.xingyu/星屿剧场/'),
        );
      }
    }
    return getApplicationSupportDirectory();
  }

  Future<(Catalog, Library, String)> load() async {
    storageNotice = null;
    buildIdentity = await BuildIdentity.load(
      bundle: widget.buildIdentityBundle,
    );
    stage = '读取剧目';
    final catalog = Catalog.parse(
      await rootBundle.loadString('assets/catalog.json'),
    );
    stage = '读取遥控页面';
    final page = await rootBundle.loadString('remote_web/index.html');
    Library? library;
    try {
      final support = widget.libraryFile == null && widget.profilesFile == null
          ? await supportDirectory()
          : null;
      final profileFile =
          widget.profilesFile ??
          (widget.libraryFile == null
              ? File.fromUri(support!.uri.resolve('profiles.json'))
              : null);
      // The loaded identity belongs to this window. Another window can
      // change the default while we are still loading the library.
      final profiles = profileFile == null
          ? null
          : (_profiles ??= ProfileStore(profileFile));
      // An explicit library may be read-only or from a newer version. Avoid
      // creating any profile sidecars until it has been opened successfully.
      final explicit = widget.libraryFile;
      if (profiles != null &&
          !profiles.isLoaded &&
          (explicit == null || await profiles.file.exists())) {
        await profiles.load();
      }
      final file = explicit ?? profiles!.libraryFileFor(profiles.current!.id);
      if (explicit == null &&
          profiles != null &&
          await profiles.migrateCurrentLibrary()) {
        await _migrateProfileSidecars(profiles.legacyLibraryFile, file);
        if (profiles.migrationBackupName case final backup?) {
          storageNotice = '原片库损坏，已隔离备份到原片库目录：$backup';
        }
      }
      library = Library(file, profileFile: profileFile);
      final backup = await library.loadOrQuarantine();
      if (backup != null) {
        storageNotice = '个人片库损坏，原文件已备份，请保留 $backup 以便恢复。';
      }
      return (catalog, library, page);
    } on Exception catch (error) {
      // An OS exception may contain the user's profile path or file contents.
      final code = error is FileSystemException
          ? error.osError?.errorCode
          : null;
      debugPrint('Library startup failed (${error.runtimeType}, OS $code)');
      final reason = switch (error) {
        NewerLibraryVersion() => '片库版本较新，请升级应用',
        FileSystemException() => libraryFailureMessage(error),
        _ => '个人片库暂时不可用',
      };
      storageNotice = '$reason。本次更改仅在本窗口有效';
      try {
        final temporary = await Library.temporary(
          source: error is FileSystemException ? library : null,
        );
        return (catalog, temporary, page);
      } finally {
        library?.dispose();
      }
    }
  }

  late Future<(Catalog, Library, String)> init = load();

  void _reloadProfile() {
    if (!mounted) return;
    setState(() {
      init = load();
    });
  }

  @override
  void dispose() {
    _profiles?.dispose();
    super.dispose();
  }

  Future<void> _migrateProfileSidecars(File legacy, File target) async {
    final oldCache = File('${legacy.path}.hongguo.json');
    final newCache = File('${target.path}.hongguo.json');
    if (await oldCache.exists() && !await newCache.exists()) {
      try {
        await newCache.parent.create(recursive: true);
        await oldCache.copy(newCache.path);
      } on FileSystemException catch (error) {
        debugPrint(
          'Hongguo cache migration failed (${error.osError?.errorCode.toString() ?? 'unknown'})',
        );
        storageNotice = '红果缓存迁移未完成，旧缓存仍保留在原片库目录。';
      }
    }

    final oldDownloads = File('${legacy.path}.downloads.json');
    final newDownloads = File('${target.path}.downloads.json');
    if (!await oldDownloads.exists() || await newDownloads.exists()) return;
    try {
      final decoded = jsonDecode(await oldDownloads.readAsString());
      if (decoded is! Map ||
          decoded['version'] != 1 ||
          decoded['jobs'] is! List) {
        return;
      }
      final oldRoot = Directory(
        '${legacy.parent.path}${Platform.pathSeparator}downloads',
      );
      final newRoot = Directory(
        '${target.parent.path}${Platform.pathSeparator}downloads',
      );
      final migratedJobs = <Map<String, Object?>>[];
      for (final item in decoded['jobs'] as List) {
        if (item is! Map) continue;
        final job = Map<String, Object?>.from(item);
        final episodeId = job['episodeId'];
        final oldPath = job['filePath'];
        if (episodeId is! String ||
            !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]*$').hasMatch(episodeId) ||
            oldPath is! String) {
          continue;
        }
        final oldMedia = File(oldPath);
        final oldPrefix = oldRoot.absolute.path + Platform.pathSeparator;
        final normalizedOld = Platform.isWindows
            ? oldMedia.absolute.path.toLowerCase()
            : oldMedia.absolute.path;
        final normalizedPrefix = Platform.isWindows
            ? oldPrefix.toLowerCase()
            : oldPrefix;
        if (!normalizedOld.startsWith(normalizedPrefix)) continue;
        final newMedia = File(
          '${newRoot.path}${Platform.pathSeparator}$episodeId.mp4',
        );
        await newMedia.parent.create(recursive: true);
        if (await oldMedia.exists()) await oldMedia.copy(newMedia.path);
        final oldPart = File('${oldMedia.path}.part');
        if (await oldPart.exists()) await oldPart.copy('${newMedia.path}.part');
        job['filePath'] = newMedia.path;
        migratedJobs.add(job);
      }
      await newDownloads.parent.create(recursive: true);
      final temp = File('${newDownloads.path}.tmp');
      await temp.writeAsString(
        jsonEncode({'version': 1, 'jobs': migratedJobs}),
        flush: true,
      );
      await temp.rename(newDownloads.path);
    } on FormatException catch (error) {
      debugPrint('Download metadata migration failed (${error.runtimeType})');
    } on FileSystemException catch (error) {
      debugPrint(
        'Download data migration failed (${error.osError?.errorCode.toString() ?? 'unknown'})',
      );
      storageNotice = '下载记录迁移未完成，旧下载数据仍保留在原片库目录。';
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: init,
    builder: (context, s) {
      if (s.connectionState == ConnectionState.done && s.hasData) {
        final (c, l, h) = s.requireData;
        return Lounge(
          key: ObjectKey(l),
          profileStore: _profiles,
          // A caller-supplied file is fixed, even with a separate profile list.
          onProfileChanged: widget.libraryFile == null ? _reloadProfile : null,
          catalog: c,
          library: l,
          html: h,
          storageNotice: storageNotice,
          source: BlenderSource(proxySettings: l.preferences.proxySettings),
          hongguo: HongguoSource(proxySettings: l.preferences.proxySettings),
          enableHongguo: true,
          localOnly: widget.localOnly,
          buildIdentity: buildIdentity,
        );
      }
      return Scaffold(
        body: Center(
          child: s.hasError
              ? FilledButton(
                  onPressed: _reloadProfile,
                  child: Text('$stage失败，点击重试'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}
