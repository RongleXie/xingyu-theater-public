part of 'main.dart';

class _Bootstrap extends StatefulWidget {
  const _Bootstrap(this.libraryFile);
  final File? libraryFile;
  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  String stage = '读取剧目';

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
    stage = '定位存储目录';
    final dir = widget.libraryFile?.parent ?? await supportDirectory();
    stage = '读取个人片库';
    final file =
        widget.libraryFile ?? File.fromUri(dir.uri.resolve('library.json'));
    final library = Library(file);
    try {
      await library.loadOrQuarantine();
    } catch (_) {
      library.dispose();
      rethrow;
    }
    return (catalog, library, page);
  }

  late Future<(Catalog, Library, String)> init = load();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: init,
    builder: (context, s) {
      if (s.hasData) {
        final (c, l, h) = s.requireData;
        return Lounge(catalog: c, library: l, html: h);
      }
      return Scaffold(
        body: Center(
          child: s.hasError
              ? FilledButton(
                  onPressed: () => setState(() => init = load()),
                  child: Text(
                    s.error is NewerLibraryVersion
                        ? '片库版本较新，请升级应用后再试'
                        : '$stage失败，点击重试',
                  ),
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}
