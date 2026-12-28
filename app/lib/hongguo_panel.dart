import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'hongguo.dart';
import 'hongguo_feed.dart';
import 'media.dart';
import 'proxy_image.dart';
import 'proxy_settings.dart';

const _gold = Color(0xffffd4ac);
const _heading = TextStyle(fontSize: 28, fontWeight: FontWeight.bold);

typedef HongguoPreviewCallback = void Function(
  Drama drama,
  Episode episode,
  MediaPlan? plan,
);

class HongguoPanel extends StatefulWidget {
  const HongguoPanel({
    super.key,
    required this.source,
    required this.feed,
    required this.library,
    required this.onBack,
    required this.onPreview,
    this.onPreviewWithPlan,
    this.onRestartPreview,
    this.resumeSeconds,
    this.active = true,
  });
  final HongguoSource source;
  final HongguoFeed feed;
  final Library library;
  ProxySettings get proxySettings => library.preferences.proxySettings;
  final VoidCallback onBack;
  final void Function(Drama, Episode) onPreview;
  final HongguoPreviewCallback? onPreviewWithPlan;
  final HongguoPreviewCallback? onRestartPreview;
  final int Function(String)? resumeSeconds;
  final bool active;

  @override
  HongguoPanelState createState() => HongguoPanelState();
}

class HongguoPanelState extends State<HongguoPanel> {
  ProxySettings get proxySettings => widget.proxySettings;
  static const _batch = 24;
  final _search = TextEditingController();
  Timer? _queryWrite;
  bool _queryPending = false;
  final _directFocus = FocusNode();
  final _nodes = <String, FocusNode>{};
  int _limit = _batch;
  String? _slug;
  HongguoCard? _detail;
  bool _fromDialog = false;

  @override
  void initState() {
    super.initState();
    final savedRank = widget.library.preferences.hongguoRank;
    _slug = widget.library.preferences.hongguoAllRanks
        ? null
        : hongguoRanks.containsKey(savedRank)
        ? savedRank
        : hongguoRanks.keys.first;
    _search.text = widget.library.preferences.hongguoQuery;
    _search.addListener(_searchChanged);
    // This feed may already have listeners higher up in the same build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final slug = _slug;
      unawaited(slug == null ? widget.feed.loadAll() : widget.feed.load(slug));
    });
  }

  @override
  void dispose() {
    _queryWrite?.cancel();
    if (_queryPending) {
      unawaited(
        widget.library
            .savePreferences(hongguoQuery: _search.text.trim())
            .catchError((Object _) {}),
      );
    }
    _search.removeListener(_searchChanged);
    _search.dispose();
    _directFocus.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _searchChanged() {
    if (!mounted) return;
    setState(() => _limit = _batch);
    _queryWrite?.cancel();
    _queryPending = true;
    final query = _search.text.trim();
    _queryWrite = Timer(const Duration(milliseconds: 300), () {
      _queryPending = false;
      unawaited(_persistPreferences(hongguoQuery: query));
    });
  }

  Future<void> _persistPreferences({
    String? hongguoRank,
    String? hongguoQuery,
    bool? hongguoAllRanks,
  }) async {
    try {
      await widget.library.savePreferences(
        hongguoRank: hongguoRank,
        hongguoQuery: hongguoQuery,
        hongguoAllRanks: hongguoAllRanks,
      );
    } on FileSystemException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(libraryFailureMessage(error))));
    } on NewerLibraryVersion catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  List<HongguoCard> get _cards =>
      _slug == null ? widget.feed.cards : widget.feed.cardsFor(_slug!);

  bool _matches(HongguoCard card) =>
      card.title.toLowerCase().contains(_search.text.trim().toLowerCase());

  bool goBack() {
    final selected = _detail;
    if (selected == null) return false;
    setState(() {
      _detail = null;
      // A previously missing rank can move this card outside the current batch.
      if (!_fromDialog) {
        final index = _cards
            .where(_matches)
            .toList()
            .indexWhere((card) => card.id == selected.id);
        if (index >= _limit) _limit = (index ~/ _batch + 1) * _batch;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _detail != null) return;
      final visible =
          !_fromDialog &&
          _cards.where(_matches).take(_limit).any((c) => c.id == selected.id);
      final target = visible ? _nodes[selected.id] : null;
      final node =
          target != null &&
              target.context?.mounted == true &&
              target.parent != null &&
              target.canRequestFocus
          ? target
          : _directFocus;
      final context = node.context;
      if (context == null || !context.mounted || node.parent == null) return;
      node.requestFocus();
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: node == _directFocus
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
    return true;
  }

  void _load(String? slug, {bool refresh = false}) {
    setState(() {
      if (_slug != slug) _limit = _batch;
      _slug = slug;
    });
    if (slug != null) {
      unawaited(_persistPreferences(hongguoRank: slug, hongguoAllRanks: false));
    } else {
      unawaited(_persistPreferences(hongguoAllRanks: true));
    }
    unawaited(
      refresh
          ? widget.feed.refreshVisible(slug)
          : slug == null
          ? widget.feed.loadAll()
          : widget.feed.load(slug),
    );
  }

  Future<void> _direct() async {
    var input = '';
    String? error;
    final id = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (_, update) {
          void submit() {
            final id = parseHongguoId(input);
            if (id == null) {
              update(() => error = '请输入数字剧号或红果官网详情链接');
              return;
            }
            Navigator.pop(dialog, id);
          }

          return AlertDialog(
            scrollable: true,
            title: const Text('按剧号或链接查剧'),
            content: SizedBox(
              width: 460,
              child: TextField(
                key: const ValueKey('hgDirectInput'),
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (text) {
                  input = text;
                  if (error != null) update(() => error = null);
                },
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  hintText: '输入剧号或粘贴官网详情链接',
                  errorText: error,
                  errorMaxLines: 2,
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('取消'),
              ),
              FilledButton(
                key: const ValueKey('hgDirectSubmit'),
                onPressed: submit,
                child: const Text('查看详情'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && id != null) {
      _open(HongguoCard(id: id, title: ''), fromDialog: true);
    }
  }

  void _open(HongguoCard card, {bool fromDialog = false}) {
    setState(() {
      _detail = card;
      _fromDialog = fromDialog;
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(
        offstage: _detail != null,
        child: ExcludeFocus(
          excluding: _detail != null,
          child: _page(context, [
            Row(
              children: [
                TextButton.icon(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('返回发现'),
                ),
                const Spacer(),
                TextButton.icon(
                  key: const ValueKey('hgRefresh'),
                  onPressed: () => _load(_slug, refresh: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('刷新'),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                const Text('红果短剧', style: _heading),
                TextButton.icon(
                  key: const ValueKey('hgDirect'),
                  focusNode: _directFocus,
                  onPressed: _direct,
                  icon: const Icon(Icons.link),
                  label: const Text('剧号 / 链接'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              '部分剧目可在应用内试看首集，更多分集请前往红果官网。',
              style: TextStyle(color: _gold),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final rank in hongguoRanks.entries)
                  TextButton(
                    autofocus: rank.key == hongguoRanks.keys.first,
                    style: _chip(rank.key == _slug),
                    onPressed: () => _load(rank.key),
                    child: Text(rank.value),
                  ),
                TextButton.icon(
                  key: const ValueKey('hgAllRanks'),
                  style: _chip(_slug == null),
                  icon: const Icon(Icons.manage_search),
                  label: const Text('八榜搜索'),
                  onPressed: () => _load(null),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('hgSearch'),
              controller: _search,
              textInputAction: TextInputAction.search,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              onChanged: (_) => setState(() => _limit = _batch),
              decoration: InputDecoration(
                hintText: _slug != null ? '搜索当前榜单的剧名' : '搜索八个榜单的剧名',
                filled: true,
                fillColor: Colors.white10,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: '清空',
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(() {
                    _search.clear();
                    _limit = _batch;
                  }),
                ),
              ),
            ),
            const SizedBox(height: 20),
            ListenableBuilder(
              listenable: widget.feed,
              builder: (_, _) => _ranking(),
            ),
          ]),
        ),
      ),
      if (_detail case final card?)
        HongguoDetails(
          card: card,
          source: widget.source,
          feed: widget.feed,
          library: widget.library,
          onPreview: widget.onPreview,
          onPreviewWithPlan: widget.onPreviewWithPlan,
          onRestartPreview: widget.onRestartPreview,
          resumeSeconds: widget.resumeSeconds,
          active: widget.active,
          onBack: goBack,
          backLabel: '返回榜单',
        ),
    ],
  );

  Widget _ranking() {
    final feed = widget.feed;
    final all = _slug == null;
    final cards = _cards;
    final failed = all ? feed.failed : feed.failed.intersection({_slug!});
    final loading = all
        ? feed.loading.isNotEmpty
        : feed.loading.contains(_slug);
    if (!all && failed.isNotEmpty && cards.isEmpty && !loading) {
      return _error('榜单加载失败', () => _load(_slug, refresh: true));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loading) const LinearProgressIndicator(),
        if (failed.isNotEmpty)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text('未加载 · ${failed.map((key) => hongguoRanks[key]).join('、')}'),
              TextButton.icon(
                icon: const Icon(Icons.refresh),
                onPressed: loading
                    ? null
                    : all
                    ? feed.retryFailed
                    : () => _load(_slug, refresh: true),
                label: const Text('重试'),
              ),
            ],
          ),
        if (failed.length == hongguoRanks.length && cards.isEmpty)
          const Text('所有榜单暂不可用，请重试或按剧号、官网链接查剧。')
        else if (cards.isNotEmpty || !loading)
          _results(cards),
      ],
    );
  }

  ButtonStyle _chip(bool selected) => TextButton.styleFrom(
    backgroundColor: selected ? _gold : Colors.white10,
    foregroundColor: selected ? Colors.black : Colors.white,
  );

  Widget _results(List<HongguoCard> cards) {
    if (cards.isEmpty) return const Text('暂无剧目');
    final matches = cards.indexed.where((e) => _matches(e.$2)).toList();
    if (matches.isEmpty) {
      return Text(_slug != null ? '当前榜单没有匹配的剧目' : '已加载的榜单没有匹配的剧目');
    }
    return LayoutBuilder(
      builder: (_, box) {
        final columns = (box.maxWidth / 160).floor().clamp(1, 6);
        final width = (box.maxWidth + 16) / columns - 16.1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_slug == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('共 ${matches.length} 部 · 已按剧号去重'),
              ),
            Wrap(
              spacing: 16,
              runSpacing: 20,
              children: [
                for (final (i, card) in matches.take(_limit))
                  _card(card, i, width),
              ],
            ),
            if (matches.length > _limit)
              TextButton(
                onPressed: () => setState(() => _limit += _batch),
                child: const Text('加载更多'),
              ),
          ],
        );
      },
    );
  }

  Widget _card(HongguoCard card, int index, double width) => SizedBox(
    key: ValueKey('hgRank-${card.id}'),
    width: width,
    child: TextButton(
      key: ValueKey('hgCard-$index'),
      focusNode: _nodes.putIfAbsent(card.id, FocusNode.new),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.all(4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      onPressed: () => _open(card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                _poster(card.posterUrl, proxySettings),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: index < 3 ? const Color(0xffbf422d) : Colors.black87,
                    borderRadius: const BorderRadius.only(
                      bottomRight: Radius.circular(12),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

class HongguoDetails extends StatefulWidget {
  const HongguoDetails({
    super.key,
    required this.card,
    required this.source,
    required this.library,
    required this.feed,
    required this.onBack,
    required this.onPreview,
    this.onPreviewWithPlan,
    this.onRestartPreview,
    this.resumeSeconds,
    this.active = true,
    this.backLabel = '返回',
  });

  final HongguoCard card;
  final HongguoSource source;
  final Library library;
  final HongguoFeed feed;
  final VoidCallback onBack;
  final void Function(Drama, Episode) onPreview;
  final HongguoPreviewCallback? onPreviewWithPlan;
  final HongguoPreviewCallback? onRestartPreview;
  final int Function(String)? resumeSeconds;
  final bool active;
  final String backLabel;

  @override
  HongguoDetailsState createState() => HongguoDetailsState();
}

class HongguoDetailsState extends State<HongguoDetails> {
  ProxySettings get proxySettings => widget.library.preferences.proxySettings;
  final _previewFocus = FocusNode();
  final _restartFocus = FocusNode();
  FocusNode? _returnFocus;
  int _generation = 0;
  Drama? _drama;
  Episode? _verifiedFirst;
  MediaPlan? _previewPlan;
  bool _loading = true;
  Object? _lookupError;
  Object? get lookupError => _lookupError;
  bool get loading => _loading;
  bool get checkingPreview => _drama != null;
  String get _selectedId => widget.card.id;

  @override
  void initState() {
    super.initState();
    unawaited(_lookup());
  }

  @override
  void didUpdateWidget(HongguoDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedId != oldWidget.card.id ||
        widget.source != oldWidget.source ||
        widget.library != oldWidget.library) {
      _returnFocus = null;
      unawaited(_lookup());
    } else if (!oldWidget.active && widget.active && _returnFocus != null) {
      final target = _returnFocus!;
      _returnFocus = null;
      final token = _generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.active || token != _generation) return;
        // Starting over clears the checkpoint and can remove its own button.
        final node = target.parent == null ? _previewFocus : target;
        final context = node.context;
        if (context == null || !context.mounted || !node.canRequestFocus) {
          return;
        }
        node.requestFocus();
        unawaited(
          Scrollable.ensureVisible(
            context,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    _previewFocus.dispose();
    _restartFocus.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final token = ++_generation;
    bool current() => mounted && token == _generation;
    final id = _selectedId;
    void remember(String title, Uri? poster) {
      unawaited(
        widget.feed.remember(
          HongguoCard(
            id: id,
            title: title,
            posterUrl: poster ?? widget.card.posterUrl,
          ),
        ),
      );
    }

    _loading = true;
    _lookupError = null;
    _drama = null;
    _verifiedFirst = null;
    _previewPlan = null;
    try {
      final show = await widget.source.detail(id);
      if (!current()) return;
      if (show.id != 'hg-$id' || show.episodes.isEmpty) {
        throw const FormatException('红果剧目信息不匹配');
      }
      remember(show.title, show.posterUrl);
      if (widget.library.following.contains(show.id)) {
        unawaited(
          widget.feed.markFollowingSeen(show).catchError((Object _) {}),
        );
      }
      setState(() => _drama = show);
      final first = show.episodes.first;
      if (first.id != 'hg-$id-1') throw const HongguoNoPreview();
      // Only a checked first episode is playable. Pass the verified plan to
      // Playback so the normal preview path does not resolve it twice.
      final plan = await widget.source.resolvePlan(first);
      if (!current()) return;
      if (plan.episodeId != first.id) {
        throw const FormatException('红果首集试看信息不匹配');
      }
      _verifiedFirst = first;
      _previewPlan = plan;
    } catch (error) {
      if (!current()) return;
      if (error is HongguoNoEpisodes) remember(error.title, error.posterUrl);
      _lookupError = error;
    }
    if (current()) setState(() => _loading = false);
  }

  void _retry() {
    setState(() {
      unawaited(_lookup());
    });
  }

  Future<void> _persist(Future<void> operation) async {
    try {
      await operation;
    } on Exception catch (error) {
      if (!mounted) return;
      final message = switch (error) {
        NewerLibraryVersion() => error.message,
        FileSystemException() => libraryFailureMessage(error),
        _ => '个人片库保存失败，请重试',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => _page(context, [
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: widget.onBack,
        icon: const Icon(Icons.arrow_back),
        label: Text(widget.backLabel),
      ),
    ),
    const SizedBox(height: 16),
    if (_loading)
      Semantics(
        label: '正在加载红果剧目详情',
        liveRegion: true,
        container: true,
        explicitChildNodes: true,
        child: const LinearProgressIndicator(key: ValueKey('hgDetailLoading')),
      ),
    if (_drama case final show?)
      _show(show.title, show.summary, show.posterUrl, show: show)
    else if (_lookupError case HongguoNoEpisodes info)
      _show(info.title, info.summary, info.posterUrl)
    else if (!_loading)
      Semantics(
        label: '红果详情加载失败',
        liveRegion: true,
        container: true,
        explicitChildNodes: true,
        child: Column(
          key: const ValueKey('hgDetailFailure'),
          children: [_error('剧集加载失败', _retry), _officialButton()],
        ),
      ),
  ]);

  Future<void> _official(Uri uri) async {
    final current = _generation;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Some TV installations have no browser. Offer the same page for copying.
    }
    if (!mounted || current != _generation) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('无法打开浏览器'),
        scrollable: true,
        content: SelectableText(uri.toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('关闭'),
          ),
          TextButton(
            autofocus: true,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: uri.toString()));
              if (dialog.mounted) Navigator.pop(dialog);
            },
            child: const Text('复制官网链接'),
          ),
        ],
      ),
    );
  }

  Widget _officialButton({bool autofocus = false}) => OutlinedButton.icon(
    key: const ValueKey('hgOfficial'),
    autofocus: autofocus,
    onPressed: () => _official(hongguoDetailUri(_selectedId)),
    icon: const Icon(Icons.open_in_new, size: 18),
    label: const Text('红果官网详情'),
  );

  void _playPreview(int token, {required bool restart}) {
    if (!mounted || !widget.active || token != _generation) return;
    final show = _drama;
    final first = _verifiedFirst;
    if (show == null || first == null) return;
    final callback = restart
        ? widget.onRestartPreview
        : widget.onPreviewWithPlan;
    if (restart && callback == null) return;
    _returnFocus = restart ? _restartFocus : _previewFocus;
    // Later attempts must resolve a fresh URL, even on the same detail page.
    final plan = _previewPlan;
    _previewPlan = null;
    if (callback != null) {
      callback(show, first, plan);
    } else {
      widget.onPreview(show, first);
    }
  }

  String _previewTime(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    return '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _previewActions({required bool retry}) => ListenableBuilder(
    listenable: widget.library,
    builder: (_, _) {
      final token = _generation;
      final first = _verifiedFirst;
      final seconds = first == null
          ? 0
          : widget.resumeSeconds?.call(first.id) ??
                widget.library.progress[first.id] ??
                0;
      return Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          if (first != null) ...[
            FilledButton.icon(
              key: const ValueKey('hgPreview'),
              focusNode: _previewFocus,
              autofocus: true,
              onPressed: () => _playPreview(token, restart: false),
              icon: const Icon(Icons.play_arrow),
              label: Text(
                seconds > 0 ? '继续试看 ${_previewTime(seconds)}' : '首集试看',
              ),
            ),
            if (seconds > 0 && widget.onRestartPreview != null)
              OutlinedButton.icon(
                key: const ValueKey('hgRestartPreview'),
                focusNode: _restartFocus,
                onPressed: () => _playPreview(token, restart: true),
                icon: const Icon(Icons.replay),
                label: const Text('从头试看'),
              ),
          ],
          _officialButton(autofocus: !_loading && first == null),
          if (retry)
            TextButton.icon(
              key: const ValueKey('hgDetailRetryPreview'),
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
        ],
      );
    },
  );

  Widget _show(String title, String summary, Uri? poster, {Drama? show}) {
    final preview = _verifiedFirst != null;
    final retry =
        !_loading &&
        _lookupError != null &&
        _lookupError is! HongguoNoEpisodes &&
        _lookupError is! HongguoNoPreview;
    final stateLabel = _loading
        ? '正在核实红果首集试看'
        : preview
        ? '红果首集试看可用'
        : retry
        ? '红果首集试看加载失败，可重试'
        : '红果详情仅支持前往官网观看';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: (MediaQuery.sizeOf(context).width * .19).clamp(
                78.0,
                205.0,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _poster(poster ?? widget.card.posterUrl, proxySettings),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _heading),
                  const SizedBox(height: 8),
                  if (show != null)
                    Text(show.genre, style: const TextStyle(color: _gold)),
                  const SizedBox(height: 14),
                  _previewActions(retry: retry),
                  const SizedBox(height: 10),
                  _personalActions(),
                  const SizedBox(height: 10),
                  Semantics(
                    label: stateLabel,
                    liveRegion: true,
                    container: true,
                    explicitChildNodes: true,
                    child: ExcludeSemantics(
                      child: Text(
                        _loading
                            ? '正在核实首集试看…'
                            : preview
                            ? '其余分集请前往红果官网观看。'
                            : retry
                            ? '首集试看信息加载失败，请重试或前往红果官网。'
                            : '暂无首集试看，请前往红果官网详情。',
                        style: const TextStyle(color: Colors.white70),
                        key: const ValueKey('hgDetailStatus'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(summary, style: const TextStyle(height: 1.6, fontSize: 16)),
        const SizedBox(height: 20),
        if (show == null)
          const Text('官网暂未列出可用分集')
        else ...[
          const Text(
            '在红果官网观看',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final episode in show.episodes)
                if (episode.sourceUrl case final uri?)
                  TextButton.icon(
                    key: ValueKey(episode.id),
                    onPressed: () => _official(uri),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(episode.title),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _personalActions() => ListenableBuilder(
    listenable: widget.library,
    builder: (_, _) {
      final library = widget.library;
      final id = 'hg-$_selectedId';
      final following = library.following.contains(id);
      final favorite = library.favorites.contains(id);
      return Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          TextButton.icon(
            key: const ValueKey('hgFollow'),
            onPressed: () => _toggleFollowing(id, following),
            icon: Icon(following ? Icons.done : Icons.add),
            label: Text(following ? '已追剧' : '加入追剧'),
          ),
          TextButton.icon(
            key: const ValueKey('hgFavorite'),
            onPressed: () => _persist(library.setFavorite(id, !favorite)),
            icon: Icon(favorite ? Icons.favorite : Icons.favorite_outline),
            label: Text(favorite ? '已收藏' : '收藏本剧'),
          ),
        ],
      );
    },
  );

  Future<void> _toggleFollowing(String id, bool following) async {
    await _persist(widget.library.setFollowing(id, !following));
    if (following) {
      if (!widget.library.following.contains(id)) {
        unawaited(widget.feed.clearFollowingUpdate(id));
      }
    } else if (widget.library.following.contains(id)) {
      final show = _drama;
      if (show != null) {
        unawaited(
          widget.feed.markFollowingSeen(show).catchError((Object _) {}),
        );
      }
    }
  }
}

Widget _page(BuildContext context, List<Widget> children) => FocusScope(
  autofocus: true,
  child: SingleChildScrollView(
    primary: false,
    padding: EdgeInsets.symmetric(
      horizontal: MediaQuery.sizeOf(context).width * .048,
      vertical: 20,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);

Widget _error(String message, VoidCallback retry) => Column(
  children: [
    Text(message),
    TextButton.icon(
      key: const ValueKey('hgDetailRetryLookup'),
      autofocus: true,
      onPressed: retry,
      icon: const Icon(Icons.refresh),
      label: const Text('重试'),
    ),
  ],
);

Widget _poster(Uri? url, ProxySettings proxySettings) {
  const placeholder = ColoredBox(
    color: Color(0xff322723),
    child: Center(child: Icon(Icons.movie_outlined, color: _gold)),
  );
  return AspectRatio(
    aspectRatio: .75,
    child: url == null
        ? placeholder
        : ProxyImage(
            url: url,
            settings: proxySettings,
            fit: BoxFit.cover,
            cacheWidth: 420,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const ColoredBox(
              color: Color(0xff322723),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.broken_image_outlined, color: _gold),
                    Text('封面加载失败'),
                  ],
                ),
              ),
            ),
          ),
  );
}
