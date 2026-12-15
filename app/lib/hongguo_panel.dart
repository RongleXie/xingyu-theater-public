import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'hongguo.dart';

class HongguoPanel extends StatefulWidget {
  const HongguoPanel({
    super.key,
    required this.source,
    required this.onBack,
    required this.onPreview,
  });
  final HongguoSource source;
  final VoidCallback onBack;
  final void Function(Drama, Episode) onPreview;

  @override
  HongguoPanelState createState() => HongguoPanelState();
}

class HongguoPanelState extends State<HongguoPanel> {
  static const _batch = 24;
  static const _gold = Color(0xffffd4ac);
  static const _heading = TextStyle(fontSize: 28, fontWeight: FontWeight.bold);
  final _search = TextEditingController();
  final _directFocus = FocusNode();
  int _limit = _batch;
  String _slug = hongguoRanks.keys.first;
  Future<HongguoRanks>? _all;
  late Future<List<HongguoCard>> _ranking = widget.source.rank(_slug);
  Future<Drama>? _detail;
  late String _selectedId;
  Uri? _selectedPoster;
  FocusNode? _cardFocus;

  @override
  void dispose() {
    _search.dispose();
    _directFocus.dispose();
    super.dispose();
  }

  bool goBack() {
    if (_detail == null) return false;
    setState(() => _detail = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _detail == null && _cardFocus?.context != null) {
        _cardFocus!.requestFocus();
      }
    });
    return true;
  }

  void _load(String? slug, {HongguoRanks? retry}) {
    setState(() {
      if (retry == null) _limit = _batch;
      if (slug == null) {
        _all = loadHongguoRanks(widget.source, retry: retry);
      } else {
        _slug = slug;
        _all = null;
        _ranking = widget.source.rank(slug);
      }
    });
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
      _open(id, focus: _directFocus);
    }
  }

  void _open(String id, {FocusNode? focus, Uri? poster}) {
    if (_detail == null) {
      _cardFocus = focus ?? FocusManager.instance.primaryFocus;
    }
    setState(() {
      _selectedId = id;
      _selectedPoster = poster;
      _detail = widget.source.detail(id);
    });
  }

  Future<void> _official(Uri uri) async {
    final current = _detail;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Some TV installations have no browser. Offer the same page for copying.
    }
    if (!mounted || current != _detail) return;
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

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(
        offstage: _detail != null,
        child: ExcludeFocus(
          excluding: _detail != null,
          child: _page([
            Row(
              children: [
                TextButton.icon(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('返回发现'),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _load(_all == null ? _slug : null),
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
                    style: _chip(_all == null && rank.key == _slug),
                    onPressed: () => _load(rank.key),
                    child: Text(rank.value),
                  ),
                TextButton.icon(
                  key: const ValueKey('hgAllRanks'),
                  style: _chip(_all != null),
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
                hintText: _all == null ? '搜索当前榜单的剧名' : '搜索八个榜单的剧名',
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
            if (_all != null)
              FutureBuilder(
                future: _all,
                builder: (_, state) {
                  final data = state.data;
                  final loading = state.connectionState != ConnectionState.done;
                  if (state.hasError) {
                    return _error('榜单加载失败', () => _load(null));
                  }
                  if (data == null) return const LinearProgressIndicator();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (loading) const LinearProgressIndicator(),
                      if (data.failed.isNotEmpty)
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(
                              '未加载 · ${data.failed.map((key) => hongguoRanks[key]).join('、')}',
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.refresh),
                              onPressed: loading
                                  ? null
                                  : () => _load(null, retry: data),
                              label: const Text('重试'),
                            ),
                          ],
                        ),
                      if (data.failed.length == hongguoRanks.length)
                        const Text('所有榜单暂不可用，请重试或按剧号、官网链接查剧。')
                      else
                        _results(data.cards),
                    ],
                  );
                },
              )
            else
              FutureBuilder(
                future: _ranking,
                builder: (_, state) {
                  if (state.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (state.hasError) {
                    return _error('榜单加载失败', () => _load(_slug));
                  }
                  return _results(state.requireData);
                },
              ),
          ]),
        ),
      ),
      if (_detail != null)
        _page([
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: goBack,
              icon: const Icon(Icons.arrow_back),
              label: const Text('返回榜单'),
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder(
            future: _detail,
            builder: (_, state) {
              if (state.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (state.error case HongguoNoEpisodes info) {
                return _show(info.title, info.summary, info.posterUrl);
              }
              if (state.hasError) {
                return Column(
                  children: [
                    _error(
                      '剧集加载失败',
                      () => _open(_selectedId, poster: _selectedPoster),
                    ),
                    _officialButton(),
                  ],
                );
              }
              final show = state.requireData;
              return _show(
                show.title,
                show.summary,
                show.posterUrl,
                show: show,
              );
            },
          ),
        ]),
    ],
  );

  ButtonStyle _chip(bool selected) => TextButton.styleFrom(
    backgroundColor: selected ? _gold : Colors.white10,
    foregroundColor: selected ? Colors.black : Colors.white,
  );

  Widget _results(List<HongguoCard> cards) {
    if (cards.isEmpty) return const Text('暂无剧目');
    final query = _search.text.trim().toLowerCase();
    final matches = cards.indexed
        .where((e) => e.$2.title.toLowerCase().contains(query))
        .toList();
    if (matches.isEmpty) {
      return Text(_all == null ? '当前榜单没有匹配的剧目' : '已加载的榜单没有匹配的剧目');
    }
    return LayoutBuilder(
      builder: (_, box) {
        final columns = (box.maxWidth / 160).floor().clamp(1, 6);
        final width = (box.maxWidth + 16) / columns - 16.1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_all != null)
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

  Widget _page(List<Widget> children) => FocusScope(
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
        autofocus: true,
        onPressed: retry,
        icon: const Icon(Icons.refresh),
        label: const Text('重试'),
      ),
    ],
  );

  Widget _poster(Uri? url) {
    const placeholder = ColoredBox(
      color: Color(0xff322723),
      child: Center(child: Icon(Icons.movie_outlined, color: _gold)),
    );
    return AspectRatio(
      aspectRatio: .75,
      child: url == null
          ? placeholder
          : Image.network(
              url.toString(),
              fit: BoxFit.cover,
              cacheWidth: 420,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }

  Widget _card(HongguoCard card, int index, double width) => SizedBox(
    width: width,
    child: TextButton(
      key: ValueKey('hgCard-$index'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.all(4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      onPressed: () => _open(card.id, poster: card.posterUrl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                _poster(card.posterUrl),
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

  Widget _officialButton({bool autofocus = false}) => OutlinedButton.icon(
    key: const ValueKey('hgOfficial'),
    autofocus: autofocus,
    onPressed: () => _official(hongguoDetailUri(_selectedId)),
    icon: const Icon(Icons.open_in_new, size: 18),
    label: const Text('红果官网详情'),
  );

  Widget _show(String title, String summary, Uri? poster, {Drama? show}) {
    final first = show?.episodes.first;
    final preview = first?.id == 'hg-$_selectedId-1';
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
                child: _poster(_selectedPoster ?? poster),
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
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (preview && show != null && first != null)
                        FilledButton.icon(
                          key: const ValueKey('hgPreview'),
                          autofocus: true,
                          onPressed: () => widget.onPreview(show, first),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('预览第 1 集'),
                        ),
                      _officialButton(autofocus: !preview),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    preview
                        ? '应用内仅支持首集试看。如无法预览，请前往红果官网详情。'
                        : '暂无首集试看，请前往红果官网详情。',
                    style: const TextStyle(color: Colors.white70),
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
}
