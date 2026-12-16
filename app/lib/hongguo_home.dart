part of 'main.dart';

const _hotRank = 'hot-drama';
const _newRank = 'new-drama';
const _cardBatch = 24;

/// A rank card has no episode data until the viewer opens its detail.
class _BrowseCard {
  const _BrowseCard.local(Drama show) : drama = show, hongguo = null;
  const _BrowseCard.hongguo(HongguoCard card) : hongguo = card, drama = null;

  final Drama? drama;
  final HongguoCard? hongguo;

  String get id => drama?.id ?? 'hg-${hongguo!.id}';
  String get title => drama?.title ?? hongguo!.title;
  String get badge => drama == null ? '红果短剧' : '共 ${drama!.episodes.length} 集';

  Widget photo({int width = 420, Alignment alignment = Alignment.center}) {
    final local = drama;
    if (local != null) return _photo(local, width: width, alignment: alignment);
    return _networkPhoto(hongguo!.posterUrl, width, alignment);
  }
}

extension _HongguoHome on _LoungeState {
  bool get canChangeSource => widget.enableHongguo && !widget.localOnly;
  bool get usingHongguo => canChangeSource && !feed.localOnly;

  void toggleSource() {
    if (tab == 0 && scroll.hasClients) scroll.jumpTo(0);
    resetCardLimit();
    featuredId = null;
    unawaited(persist(feed.setLocalOnly(!feed.localOnly)));
  }

  void selectRank(String slug) {
    resetCardLimit();
    refresh(() => rank = slug);
    unawaited(feed.load(slug));
  }

  HongguoCard cardById(String id) =>
      feed.find(id) ?? HongguoCard(id: id, title: '红果剧号 $id');

  List<_BrowseCard> personal(Iterable<String> ids) {
    final shows = {for (final d in catalog.items) d.id: d};
    return [
      for (final id in ids)
        if (shows[id] case final show?)
          _BrowseCard.local(show)
        else if (usingHongguo && id.startsWith('hg-'))
          if (parseHongguoId(id.substring(3)) case final series?)
            _BrowseCard.hongguo(cardById(series)),
    ];
  }

  List<_BrowseCard> get recent {
    final shows = {
      for (final d in catalog.items)
        for (final e in d.episodes) e.id: d.id,
    };
    return personal({
      for (final id in library.progress.keys.toList().reversed)
        if (shows[id] case final local?)
          local
        else if (id.startsWith('hg-') && id.endsWith('-1'))
          id.substring(0, id.length - 2),
    });
  }

  List<_BrowseCard> hongguoMatches() {
    final query = search.text.trim().toLowerCase();
    final direct = parseHongguoId(search.text);
    return [
      if (direct != null) _BrowseCard.hongguo(cardById(direct)),
      for (final card in feed.cards)
        if (card.id != direct && card.title.toLowerCase().contains(query))
          _BrowseCard.hongguo(card),
    ];
  }

  Widget loadingBanner(double s) => Container(
    key: const ValueKey('hongguoLoading'),
    width: 1143 * s,
    height: 246 * s,
    decoration: _glass(15 * s),
    alignment: Alignment.center,
    child: Text(
      '正在加载红果综合热播榜…',
      style: TextStyle(fontSize: 24 * s, fontWeight: FontWeight.w600),
    ),
  );

  Widget sourceStatus(String slug) {
    final cached = feed.cardsFor(slug).isNotEmpty;
    final failed = feed.failed.contains(slug);
    final pending = feed.loading.contains(slug);
    if (pending && !cached && tab == 0) return const SizedBox.shrink();
    if (!pending && !failed && cached) return const SizedBox.shrink();
    final message = pending
        ? cached
              ? '正在刷新红果榜单，当前显示上次的片单'
              : '正在加载红果榜单…'
        : failed
        ? cached
              ? '红果榜单刷新失败，当前显示上次的片单'
              : '红果榜单暂时不可用'
        : '红果榜单暂无剧目';
    return feedNotice(
      !pending && !cached && tab == 0 ? '$message，已显示本地片库' : message,
      pending ? null : () => unawaited(feed.load(slug, refresh: true)),
    );
  }

  Widget feedNotice(String message, VoidCallback? retry) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(message, style: const TextStyle(color: Color(0xffffdcb5))),
      if (retry != null)
        link(
          '重试',
          retry,
          icon: Icons.refresh,
          key: const ValueKey('retryHongguo'),
        ),
    ],
  );

  Widget homeSources(double s) {
    Widget entry(
      String label,
      IconData icon,
      String key,
      VoidCallback tap, {
      FocusNode? node,
    }) => Padding(
      padding: EdgeInsets.only(left: 12 * s),
      child: SizedBox(
        width: 120 * s,
        height: 34 * s,
        child: pill(
          .84 * s,
          label,
          tap,
          icon: icon,
          focusNode: node,
          large: true,
          key: ValueKey(key),
        ),
      ),
    );

    return Row(
      children: [
        if (canChangeSource)
          entry(
            usingHongguo ? '本地片库' : '切回红果',
            usingHongguo ? Icons.folder_outlined : Icons.live_tv,
            'toggleLocal',
            toggleSource,
          ),
        if (!widget.localOnly && !feed.localOnly)
          entry(
            '红果短剧',
            Icons.live_tv,
            'hongguoOpen',
            () => navigate(_hongguoTab),
            node: hongguoEntry,
          ),
        entry(
          '在线片库',
          Icons.public,
          'onlineOpen',
          openOnline,
          node: onlineEntry,
        ),
        SizedBox(width: 26 * s),
      ],
    );
  }
}
