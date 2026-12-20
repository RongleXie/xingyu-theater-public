import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'catalog.dart';
import 'download_store.dart';
import 'diagnostics.dart';
import 'profile_store.dart';
import 'hongguo.dart';
import 'hongguo_feed.dart';
import 'hongguo_panel.dart';
import 'online.dart';
import 'playback.dart';
import 'remote.dart';
part 'bootstrap.dart';
part 'lounge_remote.dart';
part 'online_panel.dart';
part 'search_panel.dart';
part 'screens.dart';
part 'episode_grid.dart';
part 'discover.dart';
part 'hongguo_home.dart';
part 'cover.dart';

void main(List<String> args) =>
    runApp(Theater(localOnly: args.contains('--local')));
const accent = Color(0xffffffff),
    base = Color(0xff090706),
    panel = Color(0xff242222);

class Theater extends StatelessWidget {
  const Theater({
    super.key,
    this.home,
    this.libraryFile,
    this.localOnly = false,
  });
  final File? libraryFile;
  final Widget? home;
  final bool localOnly;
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
    home: home ?? _Bootstrap(libraryFile, localOnly: localOnly),
  );
}

class Lounge extends StatefulWidget {
  const Lounge({
    super.key,
    required this.catalog,
    required this.library,
    required this.html,
    this.storageNotice,
    this.player,
    this.source = const BlenderSource(),
    this.hongguo = const HongguoSource(),
    this.enableHongguo = false,
    this.localOnly = false,
  });
  final Catalog catalog;
  final Library library;
  final String html;
  final String? storageNotice;
  final Playback? player;
  final OnlineSource source;
  final HongguoSource hongguo;
  final bool enableHongguo;
  final bool localOnly;
  @override
  State<Lounge> createState() => _LoungeState();
}

class _LoungeState extends State<Lounge> with WidgetsBindingObserver {
  late Catalog catalog = widget.catalog;
  Library get library => widget.library;
  late final Playback player =
      widget.player ??
      Playback(
        library,
        catalog,
        source: widget.source,
        hongguo: widget.hongguo,
      );
  final hongguoPanel = GlobalKey<HongguoPanelState>();
  late final feed = HongguoFeed(widget.hongguo, library);
  HongguoCard? hongguoDetail;
  String rank = _hotRank;
  String? featuredId;
  int visibleCards = _cardBatch;
  String lastQuery = '';
  Drama? preview;
  late final RemoteServer remote = RemoteServer(
    snapshot: snapshot,
    command: command,
    html: widget.html,
    posters: () async {
      final images = <String, String>{};
      for (final d in catalog.items) {
        if (d.isOnline) continue;
        final bytes = await rootBundle.load('assets/posters/${d.id}.jpg');
        images[d.id] = base64Encode(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      }
      return images;
    },
  );
  DownloadStore? downloads;
  ProfileStore? profiles;
  final search = TextEditingController();
  final onlineSearch = TextEditingController();
  bool onlineLoading = false, onlineFailed = false;
  int catalogRequest = 0;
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
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isWindows) {
      ServicesBinding.instance.defaultBinaryMessenger.setMessageHandler(
        _exitChannel,
        (_) async {
          await didRequestAppExit();
          return null;
        },
      );
    }
    final preferences = library.preferences;
    if (library.downloadsFile case final file?) {
      downloads = DownloadStore(file);
      unawaited(downloads!.load());
    }
    if (library.profilesFile case final file?) {
      profiles = ProfileStore(file);
      unawaited(profiles!.load());
    }
    columns = preferences.columns;
    posterGap = preferences.gap;
    showBackdrop = preferences.backdrop;
    player.autoNext = preferences.autoNext;
    player.addListener(playbackChanged);
    search.addListener(queryChanged);
    if (widget.enableHongguo && !widget.localOnly) unawaited(feed.start());
  }

  bool wasPlaying = false;
  String? lastSpeedNotice;
  void playbackChanged() {
    final notice = player.speedNotice;
    if (notice != lastSpeedNotice &&
        notice != null &&
        watching &&
        !showRemote) {
      revealControls();
    }
    lastSpeedNotice = notice;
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
    } on FormatException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('个人片库内容已损坏，当前操作未保存。请重启应用以隔离并恢复片库。'),
            duration: Duration(seconds: 6),
          ),
        );
      }
    } on FileSystemException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(libraryFailureMessage(error))));
      }
    }
  }

  void saveSettings({
    int? columns,
    double? gap,
    bool? backdrop,
    bool? autoNext,
  }) {
    final write = library.savePreferences(
      columns: columns,
      gap: gap,
      backdrop: backdrop,
      autoNext: autoNext,
    );
    unawaited(persist(write));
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

  void holdControls() {
    hideTimer?.cancel();
    if (mounted && watching && !controlsVisible) {
      setState(() => controlsVisible = true);
    }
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
  String? lastPlayedId;
  bool watching = false, showRemote = false;
  Timer? tick;
  List<InternetAddress>? interfaces;
  String? pairingError;
  Future<void> watch(
    Drama d,
    Episode e, {
    bool isPreview = false,
    bool startOver = false,
  }) async {
    if (_exitRequest != null) return;
    if (!watching) detailFocus = FocusManager.instance.primaryFocus;
    setState(() {
      lastPlayedId = null;
      preview = isPreview ? d : null;
      if (!isPreview) hongguoDetail = null;
      detail = isPreview ? null : d;
      watching = true;
      showRemote = false;
    });
    revealControls();
    await player.select(e, startOver: startOver);
    final nextIndex = d.episodes.indexOf(e) + 1;
    if (nextIndex > 0 && nextIndex < d.episodes.length) {
      unawaited(player.preload(d.episodes[nextIndex]));
    }
    if (mounted && watching) revealControls();
  }

  void refresh(VoidCallback fn) => setState(fn);
  void resetCardLimit() => visibleCards = _cardBatch;
  void queryChanged() {
    if (lastQuery == search.text) return;
    lastQuery = search.text;
    resetCardLimit();
  }

  FocusNode? browseFocus, detailFocus, remoteFocus;
  final posterNodes = <String, FocusNode>{};
  List<String> results = const [];
  int? resultIndex;

  void restore(FocusNode? node) {
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || node.context == null || !node.canRequestFocus) return;
      node.requestFocus();
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        Scrollable.ensureVisible(node.context!, alignmentPolicy: policy);
      }
    });
  }

  void rememberBrowseFocus(String id, int? index) {
    if (tab == 8) {
      unawaited(persist(library.remember(search.text)));
    }
    resultIndex = index;
    lastPlayedId = null;
    browseFocus = index == null
        ? FocusManager.instance.primaryFocus
        : posterNodes[id];
  }

  FocusNode? _mountedPoster(String id) {
    final node = posterNodes[id];
    if (node == null || node.context?.mounted != true) {
      return null;
    }
    return node;
  }

  void openDetail(Drama d, {int? index}) {
    rememberBrowseFocus(d.id, index);
    setState(() => detail = d);
  }

  void openHongguo(HongguoCard card, {int? index}) {
    rememberBrowseFocus('hg-${card.id}', index);
    if (index == null) featuredId = 'hg-${card.id}';
    setState(() => hongguoDetail = card);
  }

  bool get showingDetail => detail != null || hongguoDetail != null;

  final hongguoEntry = FocusNode(debugLabel: 'hongguoOpen');
  final onlineEntry = FocusNode(debugLabel: 'onlineOpen');

  void navigate(int i) {
    // Source panels replace the home subtree. Refocus once it is mounted.
    if (i == 0 && tab == _hongguoTab) restore(hongguoEntry);
    if (i == 0 && tab == _onlineTab) restore(onlineEntry);
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      if (tab == _onlineTab && i != _onlineTab) {
        catalogRequest++;
        onlineLoading = false;
        onlineSearch.clear();
      }
      tab = i;
      resetCardLimit();
      detail = null;
      hongguoDetail = null;
    });
    if (usingHongguo) {
      if (i == 4) unawaited(feed.load(_newRank));
      if (i == 5) unawaited(feed.load(rank));
      if (i == 8) unawaited(feed.loadAll());
    }
  }

  Future<void> backupDialog() async {
    final controller = TextEditingController();
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('片库备份'),
          content: SizedBox(
            width: 520,
            child: TextField(
              controller: controller,
              minLines: 5,
              maxLines: 10,
              decoration: const InputDecoration(
                hintText: '导入时粘贴 JSON。导出会复制到剪贴板。',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: await library.exportJson()),
                );
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('导出并复制'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await library.importJson(controller.text);
                  if (context.mounted) Navigator.pop(context);
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text('导入失败：$error')));
                  }
                }
              },
              child: const Text('导入'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> downloadsDialog() async {
    final store = downloads;
    if (profiles?.current?.allowDownloads == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前用户没有下载权限')),
      );
      return;
    }
    if (store == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('临时片库不支持下载任务')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('下载任务'),
        content: AnimatedBuilder(
          animation: store,
          builder: (context, _) => SizedBox(
            width: 520,
            child: store.jobs.isEmpty
                ? const Text('还没有下载任务')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final job in store.jobs)
                        ListTile(
                          title: Text(job.episodeId),
                          subtitle: Text(
                            job.state.name +
                                ' · ' +
                                job.bytes.toString() +
                                '/' +
                                job.total.toString(),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => unawaited(store.remove(job.id)),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> profilesDialog() async {
    final store = profiles;
    if (store == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('用户资料'),
        content: AnimatedBuilder(
          animation: store,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final profile in store.profiles)
                ListTile(
                  title: Text(profile.name),
                  subtitle: Text(profile.administrator ? '管理员' : '普通用户'),
                  selected: profile.id == store.current?.id,
                  onTap: () async {
                    await store.switchTo(profile.id);
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    runApp(
                      Theater(
                        libraryFile: store.libraryFileFor(profile.id),
                        localOnly: widget.localOnly,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> diagnosticsDialog() async {
    final text = redactDiagnostics(
      '版本 1.0.0\\n片库 ' +
          (library.preferences.localOnly ? '本地' : '红果') +
          '\\n追剧 ' +
          library.following.length.toString() +
          ' · 收藏 ' +
          library.favorites.length.toString(),
    );
    await showDialog<void>(
      context: context,
      builder: (context) =>
          AlertDialog(title: const Text('诊断信息'), content: SelectableText(text)),
    );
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
      lastPlayedId = player.episode?.id;
      setState(() {
        watching = false;
        preview = null;
      });
      unawaited(player.close());
      if (detail == null) restore(detailFocus);
      return;
    }
    if (showingDetail) {
      final index = resultIndex;
      if (index != null && results.isNotEmpty) {
        // A title may move or disappear while its detail is open. Resolve by
        // stable ID first, then fall back to the nearest visible card.
        final openedId = detail?.id ?? 'hg-${hongguoDetail!.id}';
        final current = results.indexOf(openedId);
        if (current >= 0) {
          if (current >= visibleCards && hongguoDetail != null) {
            visibleCards = (current ~/ _cardBatch + 1) * _cardBatch;
          }
          browseFocus = posterNodes[openedId];
        } else {
          final target = index.clamp(0, results.length - 1);
          browseFocus = _mountedPoster(results[target]);
          for (final id in results.take(visibleCards)) {
            if (browseFocus != null) break;
            browseFocus = _mountedPoster(id);
          }
        }
      }
      resultIndex = null;
      setState(() {
        detail = null;
        hongguoDetail = null;
      });
      restore(browseFocus);
      return;
    }
    if (hongguoPanel.currentState?.goBack() ?? false) return;
    if (tab != 0) navigate(0);
  }

  static const _exitChannel = 'studio.xingyu/prepare_exit';
  Future<ui.AppExitResponse>? _exitRequest;

  @override
  Future<ui.AppExitResponse> didRequestAppExit() =>
      _exitRequest ??= _prepareExit();

  Future<ui.AppExitResponse> _prepareExit() async {
    // close() clears episode synchronously. Retire the playback view first.
    hideTimer?.cancel();
    setState(() => watching = false);
    try {
      await Future.wait([player.close(), library.flush(), feed.flush()])
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      debugPrint('Timed out waiting for playback and library shutdown');
    } on Exception catch (error) {
      debugPrint('Unable to finish shutdown (${error.runtimeType})');
    }
    return ui.AppExitResponse.exit;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isWindows) {
      ServicesBinding.instance.defaultBinaryMessenger.setMessageHandler(
        _exitChannel,
        null,
      );
    }
    tick?.cancel();
    unawaited(remote.stop());
    hideTimer?.cancel();
    player.removeListener(playbackChanged);
    player.dispose();
    feed.dispose();
    library.dispose();
    scroll.dispose();
    for (final node in posterNodes.values) {
      node.dispose();
    }
    hongguoEntry.dispose();
    onlineEntry.dispose();
    search.removeListener(queryChanged);
    search.dispose();
    downloads?.dispose();
    profiles?.dispose();
    onlineSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _exitRequest != null
      ? const Scaffold(body: Center(child: Text('正在退出…')))
      : loungeView();

  Widget loungeView() => Listener(
    onPointerDown: (_) => setInputMode(false),
    child: Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) setInputMode(true);
        return KeyEventResult.ignored;
      },
      child: PopScope(
        canPop: !watching && !showRemote && !showingDetail && tab == 0,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) back();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): back,
            const SingleActivator(LogicalKeyboardKey.goBack): back,
          },
          child: Scaffold(
            bottomNavigationBar:
                !watching && !showRemote && widget.storageNotice != null
                ? Material(
                    color: const Color(0xff582d21),
                    child: SafeArea(
                      top: false,
                      minimum: const EdgeInsets.all(6),
                      child: Text(
                        widget.storageNotice!,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : null,
            body: SafeArea(
              child: ListenableBuilder(
                listenable: library,
                builder: (context, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    Offstage(
                      offstage: showRemote || watching || showingDetail,
                      child: ExcludeFocus(
                        excluding: showRemote || watching || showingDetail,
                        child: ListenableBuilder(
                          listenable: feed,
                          builder: (context, _) => browse(),
                        ),
                      ),
                    ),
                    if (showingDetail)
                      Offstage(
                        offstage: watching || showRemote,
                        child: ExcludeFocus(
                          excluding: watching || showRemote,
                          child: FocusScope(
                            autofocus: true,
                            child: hongguoDetail == null
                                ? details(detail!)
                                : HongguoDetails(
                                    source: widget.hongguo,
                                    card: hongguoDetail!,
                                    feed: feed,
                                    library: library,
                                    onBack: back,
                                    onPreview: (d, e) =>
                                        unawaited(watch(d, e, isPreview: true)),
                                  ),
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
                            final failure = player.saveError;
                            final notice = player.temporaryNotice;
                            if (failure == null && notice == null) {
                              return const SizedBox.shrink();
                            }
                            final retry =
                                failure != null && player.canRetrySave;
                            final message = [?notice, ?failure].join('\n');
                            return Material(
                              color: const Color(0xff582d21),
                              borderRadius: BorderRadius.circular(14),
                              child: TextButton.icon(
                                icon: Icon(
                                  retry ? Icons.refresh : Icons.info_outline,
                                ),
                                label: Text(
                                  retry ? '$message · 重试保存' : message,
                                ),
                                onPressed: retry ? player.retrySaves : null,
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
