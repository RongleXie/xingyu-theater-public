import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'catalog.dart';

import 'playback.dart';
import 'remote.dart';
part 'screens.dart';
part 'discover.dart';
part 'cover.dart';

void main() => runApp(const Theater());
const accent = Color(0xffffffff),
    base = Color(0xff090706),
    panel = Color(0xff242222);

class Theater extends StatelessWidget {
  const Theater({super.key, this.home, this.libraryFile});
  final File? libraryFile;
  final Widget? home;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '星屿剧场',
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme:
        ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          fontFamily: 'NotoSansSC',
        ).copyWith(
          scaffoldBackgroundColor: base,
          colorScheme: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
            primary: accent,
            surface: panel,
          ),
          focusColor: accent.withValues(alpha: .35),
          textButtonTheme: TextButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.disabled)
                    ? Colors.white38
                    : Colors.white,
              ),
              side: WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.focused)
                    ? const BorderSide(color: accent, width: 2)
                    : BorderSide.none,
              ),
            ),
          ),
        ),
    home: home ?? _Bootstrap(libraryFile),
  );
}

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
      await library.load();
    } on NewerLibraryVersion {
      library.dispose();
      rethrow;
    } on FormatException {
      await file.rename(
        '${file.path}.invalid-${DateTime.now().millisecondsSinceEpoch}',
      );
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

class Lounge extends StatefulWidget {
  const Lounge({
    super.key,
    required this.catalog,
    required this.library,
    required this.html,
    this.player,
  });
  final Catalog catalog;
  final Library library;
  final String html;
  final Playback? player;
  @override
  State<Lounge> createState() => _LoungeState();
}

class _LoungeState extends State<Lounge> {
  Catalog get catalog => widget.catalog;
  Library get library => widget.library;
  late final Playback player = widget.player ?? Playback(library, catalog);
  late final RemoteServer remote = RemoteServer(
    snapshot: snapshot,
    command: command,
    html: widget.html,
    posters: () async {
      final images = <String, String>{};
      for (final d in catalog.items) {
        final bytes = await rootBundle.load('assets/posters/${d.id}.jpg');
        images[d.id] = base64Encode(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      }
      return images;
    },
  );
  final search = TextEditingController();
  final scroll = ScrollController();
  int tab = 0, board = 0, feature = 1, category = 0;
  int columns = 6;
  double posterGap = 31.4;
  bool showBackdrop = true;
  bool controlsVisible = true;
  int calendarFilter = 0;
  Timer? hideTimer;
  @override
  void initState() {
    super.initState();
    final preferences = library.preferences;
    columns = preferences.columns;
    posterGap = preferences.gap;
    showBackdrop = preferences.backdrop;
    player.autoNext = preferences.autoNext;
    player.addListener(playbackChanged);
  }

  bool wasPlaying = false;
  void playbackChanged() {
    if (wasPlaying == player.playing) return;
    wasPlaying = player.playing;
    if (wasPlaying && watching && !showRemote) revealControls();
  }

  Future<void> persist(Future<void> op) async {
    try {
      await op;
    } on NewerLibraryVersion catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on FileSystemException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存，请检查存储空间')));
      }
    }
  }

  void saveSettings() {
    unawaited(
      persist(
        library.savePreferences(
          Preferences(
            columns: columns,
            gap: posterGap,
            backdrop: showBackdrop,
            autoNext: player.autoNext,
          ),
        ),
      ),
    );
  }

  void revealControls() {
    hideTimer?.cancel();
    if (!mounted || !watching) return;
    if (!controlsVisible) setState(() => controlsVisible = true);
    hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted &&
          watching &&
          !showRemote &&
          player.playing &&
          ModalRoute.of(context)?.isCurrent == true) {
        setState(() => controlsVisible = false);
      }
    });
  }

  KeyEventResult hiddenControls(FocusNode node, KeyEvent event) {
    if (!watching || showRemote || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (controlsVisible || !player.playing) {
      revealControls();
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      unawaited(
        player.seek(
          player.position + (key == LogicalKeyboardKey.arrowRight ? 10 : -10),
        ),
      );
      return KeyEventResult.handled;
    }
    if ([
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.space,
    ].contains(key)) {
      revealControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool keyboardNavigation = false;

  void setInputMode(bool keyboard) {
    if (keyboardNavigation != keyboard) {
      setState(() => keyboardNavigation = keyboard);
    }
  }

  Drama? detail;
  bool watching = false, showRemote = false;
  Timer? tick;
  List<InternetAddress>? interfaces;
  String? pairingError;
  bool get connected => remote.paired || remote.acceptingPair;
  Map<String, dynamic> snapshot() => {
    'generation': player.generation,
    'episode': player.episode?.id,
    'playing': player.playing,
    'phase': player.phase,
    'error': player.error,
    'position': player.position,
    'duration': player.duration,
    'boards': {
      for (final entry in catalog.boards.entries)
        entry.key: entry.value.map((d) => d.id).toList(),
    },
    'items': [
      for (final d in catalog.items)
        {
          'id': d.id,
          'title': d.title,
          'summary': d.summary,
          'genre': d.genre,
          'pinyin': d.pinyin,
          'favorite': library.favorites.contains(d.id),
          'reserved': library.reserved.contains(d.id),
          'episodes': [
            for (final e in d.episodes) {'id': e.id, 'title': e.title},
          ],
        },
    ],
  };
  Future<void> command(String action, String? id, int generation) async {
    if (!mounted || generation != player.generation) return;
    switch (action) {
      case 'select':
        final d = catalog.items.firstWhere(
          (d) => d.episodes.any((e) => e.id == id),
        );
        await watch(d, d.episodes.firstWhere((e) => e.id == id));
      case 'next':
        await player.next();
      case 'play':
        await player.play();
      case 'pause':
        await player.pause();
    }
  }

  Future<void> watch(Drama d, Episode e) async {
    if (!watching) detailFocus = FocusManager.instance.primaryFocus;
    setState(() {
      detail = d;
      watching = true;
      showRemote = false;
    });
    revealControls();
    await player.select(e);
    if (mounted && watching) revealControls();
  }

  Future<void> toggle(Drama d, bool? favorite) async {
    try {
      await (favorite == null
          ? library.toggleFollowing(d.id)
          : favorite
          ? library.toggleFavorite(d.id)
          : library.toggleReservation(d.id));
    } on NewerLibraryVersion catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on FileSystemException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存，请检查存储空间')));
      }
    }
  }

  void refresh(VoidCallback fn) => setState(fn);
  FocusNode? browseFocus, detailFocus, remoteFocus;
  void restore(FocusNode? node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node?.context != null) node!.requestFocus();
    });
  }

  void openDetail(Drama d) {
    if (tab == 8) {
      unawaited(persist(library.remember(search.text)));
    }
    browseFocus = FocusManager.instance.primaryFocus;
    setState(() => detail = d);
  }

  Future<void> disconnect() async {
    tick?.cancel();
    await remote.stop();
    if (mounted) setState(() => pairingError = null);
  }

  void navigate(int i) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      tab = i;
      detail = null;
    });
  }

  Future<void> pairing() async {
    if (!showRemote) remoteFocus = FocusManager.instance.primaryFocus;
    setState(() {
      showRemote = true;
      interfaces = null;
      pairingError = null;
    });
    try {
      final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
      if (mounted) {
        setState(
          () => interfaces = list
              .expand((i) => i.addresses)
              .where((a) => !a.isLoopback && RemoteServer.isLocal(a))
              .toList(),
        );
      }
    } on SocketException {
      if (mounted) setState(() => pairingError = '无法读取本机网络');
    }
  }

  Future<void> bind(InternetAddress address) async {
    try {
      await remote.stop();
      if (!mounted) return;
      await remote.start(address);
      if (!mounted) {
        await remote.stop();
        return;
      }
      tick?.cancel();
      tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (!connected) {
          t.cancel();
          unawaited(remote.stop());
          pairingError = '配对已结束，请重新开启';
        }
        if (showRemote || !connected) setState(() {});
      });
      setState(() => pairingError = null);
    } on SocketException {
      if (mounted) setState(() => pairingError = '当前网络不可用，请更换网络');
    }
  }

  void back() {
    if (showRemote) {
      setState(() => showRemote = false);
      if (watching) revealControls();
      restore(remoteFocus);
      return;
    }
    if (watching) {
      hideTimer?.cancel();
      setState(() => watching = false);
      unawaited(player.close());
      restore(detailFocus);
      return;
    }
    if (detail != null) {
      setState(() => detail = null);
      restore(browseFocus);
      return;
    }
    if (tab != 0) navigate(0);
  }

  @override
  void dispose() {
    tick?.cancel();
    unawaited(remote.stop());
    hideTimer?.cancel();
    player.removeListener(playbackChanged);
    player.dispose();
    library.dispose();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => setInputMode(false),
    child: Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) setInputMode(true);
        return KeyEventResult.ignored;
      },
      child: PopScope(
        canPop: !watching && !showRemote && detail == null && tab == 0,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) back();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): back,
            const SingleActivator(LogicalKeyboardKey.goBack): back,
          },
          child: Scaffold(
            body: SafeArea(
              child: ListenableBuilder(
                listenable: library,
                builder: (context, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: showRemote || watching || detail != null,
                      child: ExcludeFocus(
                        excluding: showRemote || watching || detail != null,
                        child: browse(),
                      ),
                    ),
                    if (detail != null)
                      Offstage(
                        offstage: watching || showRemote,
                        child: ExcludeFocus(
                          excluding: watching || showRemote,
                          child: FocusScope(
                            autofocus: true,
                            child: details(detail!),
                          ),
                        ),
                      ),
                    if (watching)
                      ExcludeFocus(
                        excluding: showRemote,
                        child: ListenableBuilder(
                          listenable: player,
                          builder: (context, _) => FocusScope(
                            autofocus: true,
                            onKeyEvent: hiddenControls,
                            child: screen(),
                          ),
                        ),
                      ),
                    if (!showRemote)
                      Align(
                        alignment: Alignment.topCenter,
                        child: ListenableBuilder(
                          listenable: player,
                          builder: (context, _) {
                            final message = player.saveError;
                            if (message == null) return const SizedBox.shrink();
                            return Material(
                              color: const Color(0xff582d21),
                              borderRadius: BorderRadius.circular(14),
                              child: TextButton.icon(
                                icon: const Icon(Icons.refresh),
                                label: Text('$message · 重试保存'),
                                onPressed: player.retrySaves,
                              ),
                            );
                          },
                        ),
                      ),
                    if (showRemote)
                      FocusScope(autofocus: true, child: pairScreen()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
