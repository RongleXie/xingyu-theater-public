import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'catalog.dart';
import 'crash_evidence.dart';
import 'app_capabilities.dart';
import 'download_store.dart';
import 'diagnostics.dart';
import 'profile_store.dart';
import 'media.dart';
import 'media_proxy.dart';
import 'hongguo.dart';
import 'hongguo_feed.dart';
import 'hongguo_panel.dart';
import 'online.dart';
import 'playback.dart';
import 'playback_features.dart';
import 'proxy_image.dart';
import 'proxy_settings.dart';
import 'remote.dart';
import 'remote_switch.dart';
import 'source_adapter.dart';
import 'update_manifest.dart';
import 'update_store.dart';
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
    this.profilesFile,
    this.localOnly = false,
  });
  final File? libraryFile;
  final File? profilesFile;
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
    home: home ?? _Bootstrap(libraryFile, profilesFile, localOnly: localOnly),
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
    this.feed,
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
  final HongguoFeed? feed;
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
  late final SourceAdapterResolver sourceResolver = SourceAdapterResolver(
    adapters: [BlenderSourceAdapter(source: widget.source)],
    hongguo: widget.hongguo,
  );
  late final Playback player =
      widget.player ??
      Playback(
        library,
        catalog,
        source: widget.source,
        hongguo: widget.hongguo,
        resolver: sourceResolver,
        mediaProxy: MediaProxyServer(library.preferences.proxySettings),
      );
  final hongguoPanel = GlobalKey<HongguoPanelState>();
  late final feed = widget.feed ?? HongguoFeed(widget.hongguo, library);
  HongguoCard? hongguoDetail;
  late String rank;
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
  Future<void>? _profilesLoading;
  bool _feedStarted = false;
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
  int introSkipSeconds = 0;
  int outroSkipSeconds = 0;
  int calendarFilter = 0;
  Timer? hideTimer;
  CrashEvidenceStore? crashEvidence;
  FlutterExceptionHandler? _previousFlutterError;
  FlutterExceptionHandler? _installedFlutterError;
  bool Function(Object, StackTrace)? _previousPlatformError;
  bool Function(Object, StackTrace)? _installedPlatformError;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _installCrashEvidence();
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
    rank = preferences.hongguoRank.isEmpty ? _hotRank : preferences.hongguoRank;
    if (library.downloadsFile case final file?) {
      downloads = DownloadStore(
        file,
        proxySettings: library.preferences.proxySettings,
      );
      unawaited(
        downloads!.load().catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('下载任务读取失败：$error')));
          }
        }),
      );
    }
    if (library.profilesFile case final file?) {
      profiles = ProfileStore(file);
      _profilesLoading = profiles!.load();
    }
    columns = preferences.columns;
    posterGap = preferences.gap;
    showBackdrop = preferences.backdrop;
    introSkipSeconds = preferences.introSkipSeconds;
    outroSkipSeconds = preferences.outroSkipSeconds;
    player.autoNext = preferences.autoNext;
    player.setSkipRange(
      SkipRange(
        introSeconds: preferences.introSkipSeconds,
        outroSeconds: preferences.outroSkipSeconds,
      ),
    );
    player.addListener(playbackChanged);
    search.addListener(queryChanged);
    profiles?.addListener(profilesChanged);
    if (profiles == null) {
      startAuthorizedFeed();
    } else {
      unawaited(
        _profilesLoading!.then((_) => profilesChanged()).catchError((
          Object error,
        ) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('用户资料加载失败：$error')));
          }
        }),
      );
    }
  }

  void _installCrashEvidence() {
    final file = library.crashEvidenceFile;
    if (file == null) return;
    final store = CrashEvidenceStore(file);
    crashEvidence = store;
    _previousFlutterError = FlutterError.onError;
    _installedFlutterError = (details) {
      _previousFlutterError?.call(details);
      unawaited(
        store
            .record(
              details.exception,
              details.stack ?? StackTrace.empty,
              source: 'flutter',
            )
            .catchError((Object _) {}),
      );
    };
    FlutterError.onError = _installedFlutterError;
    final dispatcher = ui.PlatformDispatcher.instance;
    _previousPlatformError = dispatcher.onError;
    _installedPlatformError = (error, stack) {
      unawaited(
        store
            .record(error, stack, source: 'platform')
            .catchError((Object _) {}),
      );
      return _previousPlatformError?.call(error, stack) ?? false;
    };
    dispatcher.onError = _installedPlatformError;
  }

  bool canAccessSource(String id) {
    final store = profiles;
    return store == null || (store.isLoaded && store.canAccessSource(id));
  }

  void startAuthorizedFeed() {
    if (!mounted ||
        _feedStarted ||
        !widget.enableHongguo ||
        widget.localOnly ||
        !canAccessSource('hongguo')) {
      return;
    }
    _feedStarted = true;
    unawaited(feed.start());
  }

  void profilesChanged() {
    if (!mounted) return;
    setState(() {});
    startAuthorizedFeed();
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
    int? introSkipSeconds,
    int? outroSkipSeconds,
  }) {
    if (introSkipSeconds != null) this.introSkipSeconds = introSkipSeconds;
    if (outroSkipSeconds != null) this.outroSkipSeconds = outroSkipSeconds;
    player.setSkipRange(
      SkipRange(
        introSeconds: this.introSkipSeconds,
        outroSeconds: this.outroSkipSeconds,
      ),
    );
    final write = library.savePreferences(
      columns: columns,
      gap: gap,
      backdrop: backdrop,
      autoNext: autoNext,
      introSkipSeconds: introSkipSeconds,
      outroSkipSeconds: outroSkipSeconds,
    );
    unawaited(persist(write));
  }

  Future<void> proxyDialog() async {
    final current = library.preferences.proxySettings;
    final host = TextEditingController(text: current.host);
    final port = TextEditingController(
      text: current.port == 0 ? '' : current.port.toString(),
    );
    final username = TextEditingController(text: current.username);
    final password = TextEditingController(text: current.password);
    var mode = current.mode;
    var error = '';
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refreshDialog) => AlertDialog(
            title: const Text('网络代理'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<ProxyMode>(
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: '代理模式'),
                  items: const [
                    DropdownMenuItem(
                      value: ProxyMode.system,
                      child: Text('环境变量代理'),
                    ),
                    DropdownMenuItem(
                      value: ProxyMode.direct,
                      child: Text('直接连接'),
                    ),
                    DropdownMenuItem(
                      value: ProxyMode.manual,
                      child: Text('手动 HTTP 代理'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) refreshDialog(() => mode = value);
                  },
                ),
                if (mode == ProxyMode.manual) ...[
                  TextField(
                    controller: host,
                    decoration: const InputDecoration(labelText: '代理主机'),
                    keyboardType: TextInputType.url,
                  ),
                  TextField(
                    controller: port,
                    decoration: const InputDecoration(labelText: '端口'),
                    keyboardType: TextInputType.number,
                  ),
                  TextField(
                    controller: username,
                    decoration: const InputDecoration(labelText: '用户名（可选）'),
                    autocorrect: false,
                  ),
                  TextField(
                    controller: password,
                    decoration: const InputDecoration(labelText: '密码（可选）'),
                    obscureText: true,
                    autocorrect: false,
                  ),
                  const Text(
                    '代理配置保存在当前用户的片库中。账号和密码仅用于代理认证。',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
                if (error.isNotEmpty)
                  Text(error, style: const TextStyle(color: Colors.redAccent)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () async {
                  final settings = ProxySettings(
                    mode: mode,
                    host: host.text,
                    port: int.tryParse(port.text) ?? 0,
                    username: username.text,
                    password: password.text,
                  );
                  if (!settings.valid) {
                    refreshDialog(() => error = '请检查代理主机和 1–65535 范围内的端口');
                    return;
                  }
                  try {
                    await library.savePreferences(proxySettings: settings);
                  } catch (failure) {
                    if (context.mounted) {
                      refreshDialog(() => error = '保存失败：$failure');
                    }
                    return;
                  }
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('代理已保存，重启应用后生效')),
                    );
                  }
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
    } finally {
      host.dispose();
      port.dispose();
      username.dispose();
      password.dispose();
    }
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
    MediaPlan? plan,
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
    await player.select(e, startOver: startOver, plan: plan);
    final nextIndex = d.episodes.indexOf(e) + 1;
    if (!isPreview && nextIndex > 0 && nextIndex < d.episodes.length) {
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

  void openSeason(Drama current, DramaSeason season) {
    if (season.upcoming) return;
    try {
      final next = current.forSeason(season);
      setState(() => detail = next);
    } on StateError catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('分季不可用：${error.message}')));
    }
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
      if (i == 1) unawaited(feed.refreshFollowingUpdates());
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
    if (profiles?.isLoaded != true) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('用户资料仍在加载')));
      return;
    }
    if (profiles?.current?.allowDownloads == false) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('当前用户没有下载权限')));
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
                            '${job.state.name} · ${job.bytes}/${job.total}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: job.state == DownloadState.downloading
                                    ? '暂停'
                                    : '开始或续传',
                                icon: Icon(
                                  job.state == DownloadState.downloading
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                ),
                                onPressed: () => unawaited(
                                  job.state == DownloadState.downloading
                                      ? store.pause(job.id)
                                      : store.download(job.id),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () =>
                                    unawaited(store.remove(job.id)),
                              ),
                            ],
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

  Future<void> downloadEpisode(Drama drama, Episode episode) async {
    final store = downloads;
    if (store == null || profiles?.isLoaded != true) return;
    if (profiles?.current?.allowDownloads == false) return;
    if (!canAccessSource(drama.sourceId)) return;
    try {
      final candidate = chooseMediaCandidate(
        episode.mediaCandidates,
        lineId: player.selectedLineId == 'default'
            ? null
            : player.selectedLineId,
      );
      final plan = candidate != null
          ? MediaPlan(
              episodeId: episode.id,
              url: candidate.url,
              headers: candidate.headers,
              quality: candidate.quality,
              lineId: candidate.lineId,
              subtitleUrls: candidate.subtitleUrls,
            )
          : drama.sourceId == 'hongguo'
          ? await widget.hongguo.resolvePlan(episode)
          : MediaPlan(
              episodeId: episode.id,
              url: await widget.source.resolve(episode),
              lineId: 'default',
              quality: 720,
            );
      final root = library.downloadsFile!.parent;
      final path =
          '${root.path}${Platform.pathSeparator}downloads${Platform.pathSeparator}${episode.id}.mp4';
      await store.enqueue(
        id: episode.id,
        episodeId: episode.id,
        url: plan.url,
        filePath: path,
      );
      await store.download(episode.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('下载失败：$error')));
      }
    }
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
                  trailing: store.canManageUsers && !profile.administrator
                      ? IconButton(
                          tooltip: '编辑权限',
                          icon: const Icon(Icons.manage_accounts_outlined),
                          onPressed: () => unawaited(editProfile(profile)),
                        )
                      : null,
                  onTap: () async {
                    await store.switchTo(profile.id);
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    runApp(
                      Theater(
                        libraryFile: store.libraryFileFor(profile.id),
                        profilesFile: store.file,
                        localOnly: widget.localOnly,
                      ),
                    );
                  },
                ),
              if (store.canManageUsers)
                TextButton.icon(
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('添加用户'),
                  onPressed: () async {
                    final name = TextEditingController();
                    final sourceIds = TextEditingController(
                      text: 'hongguo, blender',
                    );
                    var allowDownloads = false;
                    final profile = await showDialog<UserProfile>(
                      context: context,
                      builder: (context) => StatefulBuilder(
                        builder: (context, refreshDialog) => AlertDialog(
                          title: const Text('添加用户'),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextField(
                                controller: name,
                                autofocus: true,
                                decoration: const InputDecoration(
                                  labelText: '用户名',
                                ),
                              ),
                              TextField(
                                controller: sourceIds,
                                decoration: const InputDecoration(
                                  labelText: '允许站源 ID（逗号分隔）',
                                  hintText: 'hongguo, blender',
                                ),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('允许下载'),
                                value: allowDownloads,
                                onChanged: (value) =>
                                    refreshDialog(() => allowDownloads = value),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () {
                                final userName = name.text.trim();
                                if (userName.isEmpty) return;
                                final allowed = sourceIds.text
                                    .split(RegExp(r'[,，\s]+'))
                                    .where((source) => source.isNotEmpty)
                                    .toSet();
                                Navigator.pop(
                                  context,
                                  UserProfile(
                                    id: 'user-${DateTime.now().microsecondsSinceEpoch}',
                                    name: userName,
                                    sources: allowed,
                                    allowDownloads: allowDownloads,
                                  ),
                                );
                              },
                              child: const Text('创建'),
                            ),
                          ],
                        ),
                      ),
                    );
                    name.dispose();
                    sourceIds.dispose();
                    if (profile != null) await store.add(profile);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> editProfile(UserProfile profile) async {
    final profileStore = profiles;
    if (profileStore == null || !profileStore.canManageUsers) return;
    final sourceIds = TextEditingController(text: profile.sources.join(', '));
    var allowDownloads = profile.allowDownloads;
    try {
      final edited = await showDialog<UserProfile>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refreshDialog) => AlertDialog(
            title: Text('编辑 ${profile.name}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: sourceIds,
                  decoration: const InputDecoration(labelText: '允许站源 ID（逗号分隔）'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('允许下载'),
                  value: allowDownloads,
                  onChanged: (value) =>
                      refreshDialog(() => allowDownloads = value),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final allowed = sourceIds.text
                      .split(RegExp(r'[,，\s]+'))
                      .where((source) => source.isNotEmpty)
                      .toSet();
                  Navigator.pop(
                    context,
                    profile.copyWith(
                      sources: allowed,
                      allowDownloads: allowDownloads,
                    ),
                  );
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      if (edited != null) await profileStore.update(edited);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存用户权限失败：$error')));
      }
    } finally {
      sourceIds.dispose();
    }
  }

  Future<void> diagnosticsDialog() async {
    final statistics = calculateWatchStatistics([
      for (final entry in library.progress.entries)
        (seconds: entry.value, episodeId: entry.key),
    ]);
    final evidence = crashEvidence == null
        ? const <CrashEvidence>[]
        : await crashEvidence!.read().catchError(
            (_) => const <CrashEvidence>[],
          );
    final text = redactDiagnostics(
      [
        '版本 1.0.0',
        '片库 ${library.preferences.localOnly ? '本地' : '红果'}',
        '追剧 ${library.following.length} · 收藏 ${library.favorites.length}',
        '已记录进度 ${statistics.totalLabel} · ${statistics.episodes} 集',
        for (final capability in AppCapability.values)
          unsupportedCapabilityMessage(capability),
        if (evidence.isNotEmpty) '已记录崩溃证据 ${evidence.length} 条',
      ].where((line) => line.isNotEmpty).join('\n'),
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) =>
          AlertDialog(title: const Text('诊断信息'), content: SelectableText(text)),
    );
  }

  Future<void> updateDialog() async {
    final address = TextEditingController();
    var status = '输入 HTTPS 更新清单地址';
    UpdateManifest? available;
    File? packageFile;
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refreshDialog) => AlertDialog(
            title: const Text('检查更新'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: address,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: '更新清单 HTTPS 地址'),
                ),
                const SizedBox(height: 12),
                Text(status),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
              FilledButton(
                onPressed: () async {
                  final uri = Uri.tryParse(address.text.trim());
                  if (uri == null || uri.scheme != 'https') {
                    refreshDialog(() => status = '更新地址必须使用 HTTPS');
                    return;
                  }
                  refreshDialog(() => status = '正在检查…');
                  final client = HttpClient();
                  applyProxy(client, library.preferences.proxySettings);
                  try {
                    final response = await (await client.getUrl(uri)).close();
                    final body = await response.transform(utf8.decoder).join();
                    if (response.statusCode != HttpStatus.ok) {
                      throw HttpException('HTTP ${response.statusCode}');
                    }
                    final manifest = UpdateManifest.fromJson(body);
                    final comparison = compareVersions(
                      manifest.version,
                      '1.0.0',
                    );
                    if (!context.mounted) return;
                    refreshDialog(() {
                      if (comparison != null && comparison > 0) {
                        available = manifest.sha256.isEmpty ? null : manifest;
                        packageFile = library.updatePackageFile(
                          manifest.version,
                        );
                        status = manifest.sha256.isEmpty
                            ? '发现版本 ${manifest.version}，清单缺少摘要'
                            : packageFile == null
                            ? '发现版本 ${manifest.version}，无法创建下载路径'
                            : '发现版本 ${manifest.version}，可下载更新包';
                      } else {
                        available = null;
                        packageFile = null;
                        status = '当前已是最新版本';
                      }
                    });
                  } catch (error) {
                    final message = error is FormatException
                        ? '更新清单格式无效'
                        : '请求失败，请检查网络或代理设置';
                    refreshDialog(() => status = message);
                  } finally {
                    client.close(force: true);
                  }
                },
                child: const Text('检查'),
              ),
              if (available != null && packageFile != null)
                FilledButton(
                  onPressed: () async {
                    final manifest = available!;
                    final target = packageFile!;
                    refreshDialog(() => status = '正在下载更新包…');
                    try {
                      await UpdatePackageStore(
                        proxySettings: library.preferences.proxySettings,
                      ).install(manifest, target);
                      if (context.mounted) {
                        refreshDialog(
                          () => status = '更新包已下载到 ${target.path}，请按平台安装',
                        );
                      }
                    } catch (error) {
                      if (context.mounted) {
                        refreshDialog(
                          () => status = error is UpdateIntegrityError
                              ? '更新包摘要校验失败，旧文件未改变'
                              : '更新包下载失败，请稍后重试',
                        );
                      }
                    }
                  },
                  child: const Text('下载更新包'),
                ),
            ],
          ),
        ),
      );
    } finally {
      address.dispose();
    }
  }

  Future<void> remoteSwitchDialog() async {
    final address = TextEditingController();
    var status = '输入 HTTPS 远程开关地址';
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refreshDialog) => AlertDialog(
            title: const Text('远程开关诊断'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: address,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: '开关 HTTPS 地址'),
                ),
                const SizedBox(height: 12),
                Text(status),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
              FilledButton(
                onPressed: () async {
                  final uri = Uri.tryParse(address.text.trim());
                  if (uri == null || uri.scheme != 'https') {
                    refreshDialog(() => status = '远程地址必须使用 HTTPS');
                    return;
                  }
                  refreshDialog(() => status = '正在读取…');
                  try {
                    final verdict = await RemoteSwitchClient(
                      proxySettings: library.preferences.proxySettings,
                    ).fetch(uri);
                    if (!context.mounted) return;
                    refreshDialog(
                      () => status = verdict.enabled
                          ? '远程开关已启用'
                          : '远程开关已停用：${verdict.message}',
                    );
                  } catch (error) {
                    final message = error is FormatException
                        ? '远程开关格式无效'
                        : '请求失败，请检查网络或代理设置';
                    refreshDialog(() => status = message);
                  }
                },
                child: const Text('读取'),
              ),
            ],
          ),
        ),
      );
    } finally {
      address.dispose();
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
      await Future.wait([
        player.close(),
        library.flush(),
        feed.flush(),
        downloads?.pauseAll() ?? Future<void>.value(),
        downloads?.flush() ?? Future<void>.value(),
      ]).timeout(const Duration(seconds: 5));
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
    profiles?.removeListener(profilesChanged);
    profiles?.dispose();
    onlineSearch.dispose();
    if (identical(FlutterError.onError, _installedFlutterError)) {
      FlutterError.onError = _previousFlutterError;
    }
    final dispatcher = ui.PlatformDispatcher.instance;
    if (identical(dispatcher.onError, _installedPlatformError)) {
      dispatcher.onError = _previousPlatformError;
    }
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
                                    onPreviewWithPlan: (d, e, plan) =>
                                        unawaited(
                                          watch(
                                            d,
                                            e,
                                            isPreview: true,
                                            plan: plan,
                                          ),
                                        ),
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
