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
  static const _ranks = {
    'hot-real-drama': '真人剧',
    'hot-drama': '综合',
    'hot-comic-drama': '漫剧',
    'hot-ai-drama': 'AI 剧',
  };
  static const _gold = Color(0xffffd4ac);
  static const _heading = TextStyle(fontSize: 28, fontWeight: FontWeight.bold);
  final _search = TextEditingController();
  String _slug = _ranks.keys.first;
  late Future<List<HongguoCard>> _ranking = widget.source.rank(_slug);
  Future<Drama>? _detail;
  late HongguoCard _selected;
  FocusNode? _cardFocus;

  @override
  void dispose() {
    _search.dispose();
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

  void _load(String slug) {
    if (slug != _slug) _search.clear();
    setState(() {
      _slug = slug;
      _ranking = widget.source.rank(slug);
    });
  }

  void _open(HongguoCard card) {
    if (_detail == null) _cardFocus = FocusManager.instance.primaryFocus;
    setState(() {
      _selected = card;
      _detail = widget.source.detail(card.id);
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
                  onPressed: () => _load(_slug),
                  icon: const Icon(Icons.refresh),
                  label: const Text('刷新'),
                ),
              ],
            ),
            const Text('红果短剧', style: _heading),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final rank in _ranks.entries)
                  TextButton(
                    autofocus: rank.key == _ranks.keys.first,
                    style: TextButton.styleFrom(
                      backgroundColor: rank.key == _slug
                          ? _gold
                          : Colors.white10,
                      foregroundColor: rank.key == _slug
                          ? Colors.black
                          : Colors.white,
                    ),
                    onPressed: () => _load(rank.key),
                    child: Text('${rank.value}热播榜'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索当前榜单的剧名',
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
                  onPressed: () => setState(_search.clear),
                ),
              ),
            ),
            const SizedBox(height: 20),
            FutureBuilder(
              future: _ranking,
              builder: (_, state) {
                if (state.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (state.hasError) return _error('榜单加载失败', () => _load(_slug));
                final cards = state.requireData;
                if (cards.isEmpty) return const Text('本榜暂无剧目');
                final query = _search.text.trim().toLowerCase();
                final matches = cards.indexed.where(
                  (e) => e.$2.title.toLowerCase().contains(query),
                );
                if (matches.isEmpty) return const Text('当前榜单没有匹配的剧目');
                return LayoutBuilder(
                  builder: (_, box) {
                    final columns = (box.maxWidth / 160).floor().clamp(1, 6);
                    final width = (box.maxWidth + 16) / columns - 16.1;
                    return Wrap(
                      spacing: 16,
                      runSpacing: 20,
                      children: [
                        for (final (i, card) in matches) _card(card, i, width),
                      ],
                    );
                  },
                );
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
              if (state.hasError) {
                return _error('剧集加载失败', () => _open(_selected));
              }
              return _show(state.requireData);
            },
          ),
        ]),
    ],
  );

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
      onPressed: () => _open(card),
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

  Widget _show(Drama show) {
    final first = show.episodes.first;
    final preview = first.id.endsWith('-1');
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
                child: _poster(_selected.posterUrl ?? show.posterUrl),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(show.title, style: _heading),
                  const SizedBox(height: 8),
                  Text(show.genre, style: const TextStyle(color: _gold)),
                  const SizedBox(height: 14),
                  if (preview)
                    FilledButton.icon(
                      key: const ValueKey('hgPreview'),
                      autofocus: true,
                      onPressed: () => widget.onPreview(show, first),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('预览第 1 集'),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    preview ? '客户端仅播放官网公开的首集预览，完整内容请前往红果。' : '请前往红果官网观看。',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(show.summary, style: const TextStyle(height: 1.6, fontSize: 16)),
        const SizedBox(height: 20),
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
                  autofocus: !preview && episode == first,
                  onPressed: () => _official(uri),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(episode.title),
                ),
          ],
        ),
      ],
    );
  }
}
