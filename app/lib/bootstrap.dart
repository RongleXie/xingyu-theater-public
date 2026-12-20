part of 'main.dart';

class _Bootstrap extends StatefulWidget {
  const _Bootstrap(this.libraryFile, {required this.localOnly});
  final File? libraryFile;
  final bool localOnly;
  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  String stage = '读取剧目';
  String? storageNotice;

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
    stage = '读取剧目';
    final catalog = Catalog.parse(
      await rootBundle.loadString('assets/catalog.json'),
    );
    stage = '读取遥控页面';
    final page = await rootBundle.loadString('remote_web/index.html');
    Library? library;
    try {
      final support = await supportDirectory();
      final profileFile = File.fromUri(support.uri.resolve('profiles.json'));
      final profiles = ProfileStore(profileFile);
      await profiles.load();
      final current = profiles.current!;
      final profileLibrary = profiles.libraryFileFor(current.id);
      final legacy = profiles.legacyLibraryFile;
      final file =
          widget.libraryFile ??
          (current.administrator &&
                  !await profileLibrary.exists() &&
                  await legacy.exists()
              ? legacy
              : profileLibrary);
      library = Library(file, profileFile: profileFile);
      final backup = await library.loadOrQuarantine();
      storageNotice = backup == null
          ? null
          : '个人片库损坏，已启用空片库。原文件已备份到片库目录，请保留 $backup 以便恢复。';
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
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: init,
    builder: (context, s) {
      if (s.hasData) {
        final (c, l, h) = s.requireData;
        return Lounge(
          catalog: c,
          library: l,
          html: h,
          storageNotice: storageNotice,
          enableHongguo: true,
          localOnly: widget.localOnly,
        );
      }
      return Scaffold(
        body: Center(
          child: s.hasError
              ? FilledButton(
                  onPressed: () => setState(() => init = load()),
                  child: Text('$stage失败，点击重试'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}
