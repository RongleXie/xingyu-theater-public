part of 'main.dart';

const _tabs = [
  '发现',
  '追剧',
  '最近观看',
  '新剧日历',
  '新剧推荐',
  '排行榜',
  '分类',
  '我的',
  '搜索',
  '设置',
];
const _muted = Color(0xffa0a0a9);

const _missingPhoto = ColoredBox(
  color: panel,
  child: Center(child: Icon(Icons.movie_outlined)),
);

Widget _networkPhoto(
  Uri? url,
  int width,
  Alignment alignment,
  ProxySettings proxySettings,
) {
  if (url == null) return _missingPhoto;
  return ProxyImage(
    url: url,
    settings: proxySettings,
    fit: BoxFit.cover,
    alignment: alignment,
    cacheWidth: width,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const ColoredBox(
      color: panel,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [Icon(Icons.broken_image_outlined), Text('封面加载失败')],
        ),
      ),
    ),
  );
}

Widget _photo(
  Drama d, {
  int width = 420,
  Alignment alignment = Alignment.center,
  ProxySettings proxySettings = const ProxySettings(),
}) {
  if (d.isOnline) {
    return _networkPhoto(d.posterUrl, width, alignment, proxySettings);
  }
  return Image.asset(
    'assets/posters/${d.id}.jpg',
    fit: BoxFit.cover,
    alignment: alignment,
    cacheWidth: width,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => _missingPhoto,
  );
}

BoxDecoration _glass(double r) => BoxDecoration(
  borderRadius: BorderRadius.circular(r),
  border: Border.all(color: const Color(0x38ffffff)),
  gradient: const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x23ffffff), Color(0x0fffffff)],
  ),
  boxShadow: const [
    BoxShadow(color: Color(0x0c000000), blurRadius: 16, offset: Offset(0, 3)),
  ],
);

extension _Discover on _LoungeState {
  void rebuildFollowingOrder({Map<String, HongguoFollowUpdate>? updates}) {
    final original = personal(library.following);
    final positions = {
      for (final (index, card) in original.indexed) card.id: index,
    };
    final ordered = original.map((card) => card.id).toList();
    if (followingUpdatesFirst) {
      final snapshot = updates ?? feed.followingUpdates;
      ordered.sort((a, b) {
        final aCount = snapshot[a]?.newEpisodeCount ?? 0;
        final bCount = snapshot[b]?.newEpisodeCount ?? 0;
        if ((aCount > 0) != (bCount > 0)) return aCount > 0 ? -1 : 1;
        final countOrder = bCount.compareTo(aCount);
        return countOrder != 0
            ? countOrder
            : positions[a]!.compareTo(positions[b]!);
      });
    }
    followingOrderIds
      ..clear()
      ..addAll(ordered);
    followingOrderBatch = feed.followingUpdateBatchCount;
  }

  List<_BrowseCard> orderedFollowing(Map<String, HongguoFollowUpdate> updates) {
    // A batch can start and finish between frames. Its completion count also
    // observes that case without treating read-state changes as a refresh.
    if (followingOrderBatch != feed.followingUpdateBatchCount &&
        feed.followingUpdateLoading.isEmpty) {
      rebuildFollowingOrder(updates: updates);
    }
    final current = {
      for (final card in personal(library.following)) card.id: card,
    };
    followingOrderIds.removeWhere((id) => !current.containsKey(id));
    final known = followingOrderIds.toSet();
    followingOrderIds.addAll(current.keys.where((id) => !known.contains(id)));
    return [for (final id in followingOrderIds) current[id]!];
  }

  Widget followingOrderControl(bool updatesFirst) => Semantics(
    selected: followingUpdatesFirst == updatesFirst,
    child: link(
      updatesFirst ? '更新优先' : '原顺序',
      () => refresh(() {
        followingUpdatesFirst = updatesFirst;
        rebuildFollowingOrder();
        resetCardLimit();
      }),
      selected: followingUpdatesFirst == updatesFirst,
      key: ValueKey(
        updatesFirst ? 'followingUpdatesFirst' : 'followingOriginalOrder',
      ),
    ),
  );

  Widget followingCardStatus(
    _BrowseCard card,
    double s,
    HongguoFollowUpdate? update, {
    required bool loading,
    required bool failed,
  }) {
    final message = loading
        ? update == null
              ? '正在核验'
              : '正在核验 · 保留缓存'
        : failed
        ? update == null
              ? '核验失败 · 暂无成功结果'
              : '刷新失败 · 使用缓存'
        : update != null
        ? '最近成功核验'
        : '尚未核验';
    DateTime? checked;
    if (update != null) {
      try {
        checked = DateTime.fromMillisecondsSinceEpoch(update.checkedAt);
      } on ArgumentError {
        // An out-of-range optional cache timestamp must not break browsing.
      }
    }
    String two(int value) => value.toString().padLeft(2, '0');
    final date = checked == null
        ? null
        : '${checked.year.toString().padLeft(4, '0')}-${two(checked.month)}-${two(checked.day)} ${two(checked.hour)}:${two(checked.minute)}';
    final spokenDate = checked == null
        ? null
        : '${checked.year}年${checked.month}月${checked.day}日 ${checked.hour}时${two(checked.minute)}分';
    final semantics = [
      message,
      if (spokenDate != null) '上次成功核验，$spokenDate',
      if (update != null && spokenDate == null) '成功核验时间不可用',
    ].join('，');
    return Semantics(
      key: ValueKey('follow-status-${card.id}'),
      label: semantics,
      container: true,
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.only(top: 5 * s),
          child: Column(
            children: [
              Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 10 * s),
              ),
              if (date != null)
                Text(
                  loading || failed ? '上次成功 $date' : date,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white60, fontSize: 10 * s),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget followingFilter(bool updated) => Semantics(
    selected: followingUpdatesOnly == updated,
    child: link(
      updated ? '有更新' : '全部',
      () => refresh(() {
        followingUpdatesOnly = updated;
        resetCardLimit();
      }),
      selected: followingUpdatesOnly == updated,
      key: ValueKey(updated ? 'followingUpdated' : 'followingAll'),
      focusNode: updated ? null : followingAllEntry,
    ),
  );

  Widget followingUpdateStatus(
    double s,
    Map<String, HongguoFollowUpdate> updates,
  ) {
    final followed = library.following.where((id) => id.startsWith('hg-'));
    if (followed.isEmpty) return const SizedBox.shrink();
    final failed = feed.followingUpdateFailed
        .where((id) => library.following.contains(id))
        .length;
    final cachedFailures = feed.followingUpdateFailed
        .where(
          (id) => library.following.contains(id) && updates.containsKey(id),
        )
        .length;
    final loading = feed.followingUpdateLoading
        .where((id) => library.following.contains(id))
        .length;
    final checked = followed.every((id) => updates[id]?.checkedAt != null);
    final total = feed.newFollowingEpisodeCount;
    final status = loading > 0
        ? '正在检查 $loading 部红果追剧更新'
        : failed > 0
        ? cachedFailures == failed
              ? '$failed 部剧暂时无法刷新，已保留上次结果'
              : cachedFailures == 0
              ? '$failed 部剧暂时无法获取更新，可重试'
              : '$failed 部剧暂时无法刷新，$cachedFailures 部保留上次结果'
        : total > 0
        ? '发现 $total 集已公开的新分集'
        : checked
        ? '检查完成，暂未发现新分集'
        : '打开本页后会检查已追剧目的公开分集';
    return Padding(
      padding: EdgeInsets.only(bottom: 8 * s),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10 * s,
        runSpacing: 4 * s,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(status, style: const TextStyle(color: Colors.white70)),
          ),
          if (failed > 0)
            link(
              '重试失败项',
              () => unawaited(feed.retryFailedFollowingUpdates()),
              key: const ValueKey('retryFollowingUpdates'),
              icon: Icons.refresh,
            ),
          const Text(
            '更新仅指官网已列分集，站内仍仅提供首集试看',
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Episode resumeEpisode(Drama d) {
    for (final id in library.progress.keys.toList().reversed) {
      for (final e in d.episodes) {
        if (e.id == id) return e;
      }
    }
    return d.episodes.first;
  }

  Widget ambient(Drama d) => browseBackground(_BrowseCard.local(d));

  Widget browseBackground(_BrowseCard d) => Stack(
    fit: StackFit.expand,
    children: [
      if (showBackdrop) ...[
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xff30241c),
                Color(0xff171310),
                Color(0xff402923),
                Color(0xff302016),
                Color(0xff0f0a08),
                Color(0xff050302),
              ],
              stops: [0, .09, .42, .60, .88, 1],
            ),
          ),
        ),
        Opacity(
          opacity: .065,
          child: ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Colors.white, Colors.transparent],
              stops: [0, .48, .78],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 34,
                sigmaY: 34,
                tileMode: ui.TileMode.clamp,
              ),
              child: d.photo(
                width: 96,
                alignment: const Alignment(0, -.45),
                proxySettings: library.preferences.proxySettings,
              ),
            ),
          ),
        ),
        const CustomPaint(painter: _HeaderLights()),
      ] else
        const ColoredBox(color: base),
    ],
  );
  Widget pill(
    double s,
    String label,
    VoidCallback tap, {
    IconData? icon,
    bool active = false,
    bool focus = false,
    FocusNode? focusNode,
    bool large = false,
    bool glass = true,
    Key? key,
  }) => DecoratedBox(
    decoration: glass
        ? _glass(40 * s)
        : BoxDecoration(
            borderRadius: BorderRadius.circular(40 * s),
            boxShadow: active
                ? const [
                    BoxShadow(
                      blurRadius: 14,
                      offset: Offset(0, 3),
                      color: Colors.black45,
                    ),
                  ]
                : null,
          ),
    child: TextButton(
      key: key,
      autofocus: focus,
      focusNode: focusNode,
      onPressed: tap,
      style:
          TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
            backgroundColor: active
                ? Colors.white
                : large
                ? const Color(0x14ffffff)
                : null,
            foregroundColor: active
                ? Colors.black
                : large
                ? Colors.white
                : _muted,
          ).copyWith(
            side: keyboardNavigation
                ? null
                : const WidgetStatePropertyAll(BorderSide.none),
            overlayColor: keyboardNavigation
                ? null
                : WidgetStateProperty.resolveWith(
                    (states) =>
                        states.contains(WidgetState.hovered) ||
                            states.contains(WidgetState.pressed)
                        ? Colors.white12
                        : Colors.transparent,
                  ),
          ),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Icon(
                icon,
                size: (large || label.isEmpty ? 20 : 18) * s,
                color: large
                    ? Colors.white
                    : label.isEmpty
                    ? const Color(0xffdddde2)
                    : _muted,
              ),
            if (icon != null && label.isNotEmpty) SizedBox(width: 8 * s),
            if (label.isNotEmpty)
              Text(
                label,
                style: TextStyle(
                  fontSize: (large ? 19 : 16) * s,
                  letterSpacing: 0,
                  height: 1.3,
                  fontWeight: active || large
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    ),
  );
  Widget header(double s) {
    const actions = [
      Icons.grid_view_rounded,
      Icons.person_outline_rounded,
      Icons.search_rounded,
      Icons.settings_outlined,
    ];
    return SizedBox(
      height: 100 * s,
      child: Stack(
        children: [
          Positioned(
            left: 54 * s,
            top: 40 * s,
            width: 124 * s,
            height: 46 * s,
            child: pill(
              s,
              connected ? '遥控中' : '手机遥控',
              pairing,
              icon: Icons.phonelink_ring_outlined,
            ),
          ),
          Positioned(
            top: 38 * s,
            left: 353 * s,
            width: 558 * s,
            height: 50 * s,
            child: Container(
              decoration: _glass(30 * s),
              padding: EdgeInsets.all(3 * s),
              child: Row(
                children: [
                  for (int i = 0; i < 6; i++)
                    Expanded(
                      flex: const [72, 74, 105, 105, 105, 89][i],
                      child: pill(
                        s,
                        _tabs[i],
                        () => navigate(i),
                        glass: false,
                        active: tab == i,
                      ),
                    ),
                ],
              ),
            ),
          ),
          for (int i = 0; i < 4; i++)
            Positioned(
              left: (966 + i * 61 + (i == 3 ? 10 : 0)) * s,
              top: 38 * s,
              width: 50 * s,
              height: 50 * s,
              child: Tooltip(
                message: _tabs[6 + i],
                child: pill(
                  s,
                  '',
                  () => navigate(6 + i),
                  icon: actions[i],
                  key: ValueKey('action-$i'),
                ),
              ),
            ),
          Positioned(
            left: 1148 * s,
            top: 53 * s,
            width: 1,
            height: 20 * s,
            child: const ColoredBox(color: Colors.white12),
          ),
        ],
      ),
    );
  }

  Widget spotlight(double s, List<_BrowseCard> features, int current) {
    final d = features[current];
    final show = d.drama;
    void select(int index) => refresh(() {
      if (show == null) {
        featuredId = features[index].id;
      } else {
        feature = index;
      }
    });
    void step(int delta) => select((current + delta) % features.length);
    Widget edge(Widget button, LogicalKeyboardKey key, int direction) =>
        CallbackShortcuts(
          bindings: {
            SingleActivator(key): () {
              setInputMode(true);
              step(direction);
            },
          },
          child: button,
        );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.pageDown): () => step(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => step(-1),
      },
      child: GestureDetector(
        onHorizontalDragEnd: (e) {
          if ((e.primaryVelocity ?? 0).abs() > 100) {
            step(e.primaryVelocity! < 0 ? 1 : -1);
          }
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15 * s),
          child: SizedBox(
            key: const ValueKey('spotlight'),
            height: 246 * s,
            width: 1143 * s,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (d.id == 'lantern') ...[
                  Transform.scale(
                    scale: 1.31,
                    alignment: Alignment.centerLeft,
                    child: d.photo(
                      width: 1440,
                      alignment: const Alignment(0, -.68),
                      proxySettings: library.preferences.proxySettings,
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0x24181410),
                          Color(0x40a65324),
                          Color(0x60e58d47),
                        ],
                        stops: [0, .76, 1],
                      ),
                    ),
                  ),
                ] else
                  d.photo(
                    width: 1280,
                    alignment: Alignment(0, show == null ? -.65 : -.2),
                    proxySettings: library.preferences.proxySettings,
                  ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xf01d1715),
                        Color(0x851a0e0b),
                        Color(0x05130b06),
                      ],
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Color(0x12000000),
                        Color(0xb1090504),
                      ],
                      stops: [0, .4, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  right: 50 * s,
                  top: 26 * s,
                  child: Text(
                    d.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 30 * s,
                      color: Colors.white,
                      height: 1.34,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  top: 77 * s,
                  child: Text(
                    show == null
                        ? '红果短剧 · 综合热播榜 第${current + 1}名'
                        : '${d.badge} · ${show.genre}',
                    style: TextStyle(
                      fontSize: 15 * s,
                      color: Colors.white.withValues(alpha: .84),
                    ),
                  ),
                ),
                if (show != null)
                  Positioned(
                    left: 27 * s,
                    top: 113 * s,
                    right: 90 * s,
                    child: Text(
                      show.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15 * s,
                        height: 1.55,
                        color: const Color(0xc2ffffff),
                      ),
                    ),
                  ),
                Positioned(
                  left: 27 * s,
                  top: 167 * s,
                  width: 106 * s,
                  height: 45 * s,
                  child: edge(
                    pill(
                      s,
                      show == null ? '上一部' : '播放',
                      () => show == null
                          ? step(-1)
                          : unawaited(watch(show, resumeEpisode(show))),
                      key: ValueKey(
                        show == null ? 'spotlight-prev' : 'spotlight-play',
                      ),
                      icon: show == null
                          ? Icons.chevron_left
                          : Icons.play_arrow_rounded,
                      large: true,
                    ),
                    LogicalKeyboardKey.arrowLeft,
                    -1,
                  ),
                ),
                Positioned(
                  left: 147 * s,
                  top: 167 * s,
                  width: 106 * s,
                  height: 45 * s,
                  child: edge(
                    pill(
                      s,
                      '详情',
                      () => show == null
                          ? openHongguo(d.hongguo!)
                          : openDetail(show),
                      key: const ValueKey('spotlight-detail'),
                      icon: Icons.info_outline_rounded,
                      large: true,
                      focus: true,
                    ),
                    LogicalKeyboardKey.arrowRight,
                    1,
                  ),
                ),
                if (show != null)
                  Positioned(
                    left: 27 * s,
                    top: 220 * s,
                    child: Text(
                      d.badge,
                      style: TextStyle(color: Colors.white38, fontSize: 15 * s),
                    ),
                  ),
                Positioned(
                  bottom: 6 * s,
                  right: 20 * s,
                  height: 30 * s,
                  child: Row(
                    children: [
                      for (int i = 0; i < features.length; i++)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => select(i),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.4 * s,
                              vertical: 12 * s,
                            ),
                            child: Container(
                              width: (current == i ? 17 : 6) * s,
                              decoration: BoxDecoration(
                                color: current == i
                                    ? Colors.white
                                    : Colors.white38,
                                borderRadius: BorderRadius.circular(6 * s),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: Semantics(
                      label: '推荐 ${current + 1} / ${features.length}',
                      onIncrease: () => step(1),
                      onDecrease: () => step(-1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget poster(
    _BrowseCard d,
    int index,
    double s, {
    String? shelf,
    HongguoFollowUpdate? followUpdate,
    bool followLoading = false,
    bool followFailed = false,
  }) {
    final show = d.drama;
    final episodeId = show == null ? '${d.id}-1' : resumeEpisode(show).id;
    final time = player.resumeSeconds(episodeId);
    return SizedBox(
      key: ValueKey('tile-${shelf ?? ''}-${d.id}'),
      width: 160 * s,
      child: Semantics(
        label: '${d.title}，${d.badge}，打开详情',
        button: true,
        child: TextButton(
          key: ValueKey(shelf == null ? d.id : '$shelf-${d.id}'),
          focusNode: tab == 0 && show != null
              ? null
              : posterNodes.putIfAbsent(d.id, FocusNode.new),
          onPressed: () => show == null
              ? openHongguo(d.hongguo!, index: index)
              : openDetail(show, index: tab == 0 ? null : index),
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9 * s),
            ),
          ),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9 * s),
                child: SizedBox(
                  height: 213 * s,
                  width: 160 * s,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (show == null)
                        d.photo(
                          proxySettings: library.preferences.proxySettings,
                        )
                      else
                        _PosterArt(
                          show,
                          proxySettings: library.preferences.proxySettings,
                        ),
                      if (followUpdate != null &&
                          followUpdate.newEpisodeCount > 0)
                        Positioned(
                          top: 6 * s,
                          right: 6 * s,
                          child: Semantics(
                            label: '更新 ${followUpdate.newEpisodeCount} 集',
                            child: Container(
                              key: ValueKey('follow-update-${d.id}'),
                              padding: EdgeInsets.symmetric(
                                horizontal: 7 * s,
                                vertical: 3 * s,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xffa8482c),
                                borderRadius: BorderRadius.circular(7 * s),
                              ),
                              child: Text(
                                '更新 ${followUpdate.newEpisodeCount} 集',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11 * s,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 6 * s,
                        bottom: 5 * s,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6 * s,
                            vertical: 2 * s,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black45,
                            borderRadius: BorderRadius.circular(5 * s),
                          ),
                          child: Text(
                            time > 0 ? '续播 ${_time(time)}' : d.badge,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12 * s,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 10 * s),
              if (tab == 3 && calendarFilter == 0)
                Text(
                  '下一季 · 周${["一", "二", "三", "四", "五", "六", "日"][index % 7]} 20:00',
                  style: TextStyle(color: Colors.white70, fontSize: 14 * s),
                ),
              Text(
                '${tab == 5 ? "${index + 1}   " : ""}${d.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12 * s,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                ),
              ),
              if (tab == 1 && usingHongguo && d.hongguo != null)
                followingCardStatus(
                  d,
                  s,
                  followUpdate,
                  loading: followLoading,
                  failed: followFailed,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget browse() {
    if (tab == _hongguoTab) {
      if (!canAccessSource('hongguo')) {
        return const Center(child: Text('当前用户没有权限访问红果站源'));
      }
      return HongguoPanel(
        key: hongguoPanel,
        source: widget.hongguo,
        feed: feed,
        library: library,
        onBack: () => navigate(0),
        active: !watching && !showRemote,
        resumeSeconds: player.resumeSeconds,
        onRestartPreview: restartPreview,
        onPreview: (d, e) => unawaited(watch(d, e, isPreview: true)),
        onPreviewWithPlan: (d, e, plan) =>
            unawaited(watch(d, e, isPreview: true, plan: plan)),
      );
    }
    if (tab == _onlineTab) {
      if (!canAccessSource('blender')) {
        return const Center(child: Text('当前用户没有权限访问在线片库'));
      }
      return onlinePanel();
    }
    final genres = ['全部', ...catalog.items.map((d) => d.genre).toSet()];
    final hot = usingHongguo ? feed.cardsFor(_hotRank) : const <HongguoCard>[];
    final loadingHome =
        usingHongguo &&
        hot.isEmpty &&
        !feed.failed.contains(_hotRank) &&
        !feed.loaded.contains(_hotRank);
    final features = [...catalog.items];
    final lantern = features.indexWhere((d) => d.id == 'lantern');
    if (lantern > 1) features.insert(1, features.removeAt(lantern));
    final slides = hot.isNotEmpty
        ? hot.take(6).map(_BrowseCard.hongguo).toList()
        : features.take(6).map(_BrowseCard.local).toList();
    final current = hot.isEmpty
        ? feature % slides.length
        : slides
              .indexWhere((d) => d.id == featuredId)
              .clamp(0, slides.length - 1);
    final selected = slides[current];
    final ranks = catalog.boards.keys.toList();
    final newest = catalog.boards['新剧榜'] ?? catalog.items;
    final splitSearch = usingHongguo && tab == 8;
    final localMatches = tab == 8
        ? catalog
              .search(search.text)
              .where((d) => !splitSearch || !d.isOnline)
              .map(_BrowseCard.local)
              .toList()
        : const <_BrowseCard>[];
    final slug = tab == 4
        ? _newRank
        : tab == 5
        ? rank
        : _hotRank;
    // The feed returns an immutable copy. Share one snapshot across the list,
    // status and badges instead of copying the entire map for each card.
    final updates = tab == 1 && usingHongguo
        ? feed.followingUpdates
        : const <String, HongguoFollowUpdate>{};
    final checking = tab == 1 && usingHongguo
        ? feed.followingUpdateLoading
        : const <String>{};
    final failedChecks = tab == 1 && usingHongguo
        ? feed.followingUpdateFailed
        : const <String>{};
    final filterUpdates = tab == 1 && usingHongguo && followingUpdatesOnly;
    final followed = tab == 1
        ? orderedFollowing(updates)
        : const <_BrowseCard>[];
    final List<_BrowseCard> entries = switch (tab) {
      1 when filterUpdates =>
        followed
            .where((card) => (updates[card.id]?.newEpisodeCount ?? 0) > 0)
            .toList(),
      1 => followed,
      2 => recent,
      3 => (switch (calendarFilter) {
        0 => newest,
        1 => catalog.items,
        _ =>
          catalog.items.where((d) => library.reserved.contains(d.id)).toList(),
      }).map(_BrowseCard.local).toList(),
      4 || 5 when usingHongguo =>
        feed.cardsFor(slug).map(_BrowseCard.hongguo).toList(),
      4 => newest.map(_BrowseCard.local).toList(),
      5 =>
        catalog.boards.values.elementAt(board).map(_BrowseCard.local).toList(),
      6 =>
        catalog.items
            .where((d) => category == 0 || d.genre == genres[category])
            .map(_BrowseCard.local)
            .toList(),
      7 => personal(library.favorites),
      8 => usingHongguo ? hongguoMatches() : localMatches,
      0 when loadingHome => const [],
      0 when hot.isNotEmpty => hot.map(_BrowseCard.hongguo).toList(),
      0 => [
        ...catalog.items
            .where((d) => d != selected.drama)
            .take(5)
            .map(_BrowseCard.local),
        selected,
      ],
      _ => const [],
    };
    final visible = usingHongguo ? entries.take(visibleCards) : entries;
    results = [
      for (final d in entries) d.id,
      if (splitSearch)
        for (final d in localMatches) d.id,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final s = box.maxWidth / 1264;
        final tileScale =
            s * (1117 - (columns - 1) * posterGap) / columns / 160;
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.12,
          child: Stack(
            fit: StackFit.expand,
            children: [
              browseBackground(selected),
              Column(
                children: [
                  SizedBox(height: 100 * s),
                  Expanded(
                    child: RawScrollbar(
                      radius: Radius.circular(4 * s),
                      thickness: 6.6 * s,
                      crossAxisMargin: 1.4 * s,
                      thumbColor: const Color(0x55ffffff),
                      thumbVisibility: true,
                      controller: scroll,
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context)
                            .copyWith(scrollbars: false),
                        child: SingleChildScrollView(
                          controller: scroll,
                          padding: EdgeInsets.fromLTRB(
                            60.5 * s,
                            21 * s,
                            60.5 * s,
                            36 * s,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(width: double.infinity),
                              if (tab == 0)
                                if (loadingHome)
                                  loadingBanner(s)
                                else
                                  spotlight(s, slides, current),
                              if (tab == 5 && usingHongguo)
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    for (final list in hongguoRanks.entries)
                                      link(
                                        list.value,
                                        () => selectRank(list.key),
                                        selected: list.key == rank,
                                      ),
                                  ],
                                )
                              else if (tab == 5 || tab == 6)
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    for (final (i, name)
                                        in (tab == 5 ? ranks : genres).indexed)
                                      link(
                                        name,
                                        () => refresh(() {
                                          if (tab == 5) {
                                            board = i;
                                          } else {
                                            category = i;
                                          }
                                        }),
                                        selected:
                                            i == (tab == 5 ? board : category),
                                      ),
                                  ],
                                ),
                              if (tab == 3)
                                Wrap(
                                  spacing: 10,
                                  children: [
                                    for (final (i, label) in [
                                      '待上线',
                                      '已上线',
                                      '已预约',
                                    ].indexed)
                                      link(
                                        label,
                                        () => refresh(() => calendarFilter = i),
                                        selected: calendarFilter == i,
                                      ),
                                  ],
                                ),
                              if (tab == 8) searchPanel(s),
                              if (tab == 7)
                                Wrap(
                                  children: [
                                    link('我的追剧', () => navigate(1)),
                                    link('已预约的剧', () {
                                      calendarFilter = 2;
                                      navigate(3);
                                    }),
                                    link('观看历史', () => navigate(2)),
                                  ],
                                ),
                              Padding(
                                padding: EdgeInsets.only(
                                  top: 19 * s,
                                  bottom: 11 * s,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      switch (tab) {
                                        0 => '热门剧',
                                        1 => '我的追剧',
                                        3 => [
                                          '下一季预告 · 离线示例',
                                          '已上线剧目',
                                          '已预约的剧',
                                        ][calendarFilter],
                                        5 =>
                                          usingHongguo
                                              ? hongguoRanks[rank]!
                                              : ranks[board],
                                        7 => '我的收藏',
                                        8 =>
                                          splitSearch ? '红果短剧 · 八榜搜索' : '搜索结果',
                                        _ => _tabs[tab],
                                      },
                                      style: TextStyle(
                                        fontSize: 27 * s,
                                        color: Colors.white,
                                        height: 1.35,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (tab == 0) ...[
                                      const Spacer(),
                                      homeSources(s),
                                    ],
                                    if (tab == 1 &&
                                        usingHongguo &&
                                        library.following.any(
                                          (id) => id.startsWith('hg-'),
                                        )) ...[
                                      const Spacer(),
                                      link(
                                        feed.followingUpdateLoading.isEmpty
                                            ? '刷新追剧更新'
                                            : '检查中…',
                                        feed.followingUpdateLoading.isEmpty
                                            ? () => unawaited(
                                                feed.refreshFollowingUpdates(),
                                              )
                                            : null,
                                        key: const ValueKey(
                                          'refreshFollowingUpdates',
                                        ),
                                        icon: Icons.refresh,
                                      ),
                                    ],
                                    if (tab == 2 &&
                                        downloads != null &&
                                        profiles?.isLoaded == true) ...[
                                      const Spacer(),
                                      link(
                                        '已下载',
                                        () => unawaited(
                                          downloadsDialog(completedOnly: true),
                                        ),
                                        key: const ValueKey('recentDownloads'),
                                        focusNode: recentDownloadsEntry,
                                        icon: Icons.download_done,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              // Keep the way back to All even if the last match disappears.
                              if (tab == 1 &&
                                  usingHongguo &&
                                  (filterUpdates ||
                                      (entries.length > 1 &&
                                          entries.any(
                                            (entry) => entry.hongguo != null,
                                          ))))
                                Wrap(
                                  spacing: 8 * s,
                                  children: [
                                    followingFilter(false),
                                    followingFilter(true),
                                    followingOrderControl(false),
                                    followingOrderControl(true),
                                  ],
                                ),
                              if (tab == 1 && usingHongguo)
                                followingUpdateStatus(s, updates),
                              if (usingHongguo &&
                                  ((tab == 0 && !loadingHome) ||
                                      tab == 4 ||
                                      tab == 5))
                                sourceStatus(slug),
                              if (splitSearch) searchStatus(entries.isEmpty),
                              if (tab == 9) ...[
                                const Text('界面与播放', style: _heading),
                                if (canChangeSource)
                                  SwitchListTile(
                                    title: const Text('仅使用本地片库'),
                                    value: feed.localOnly,
                                    onChanged: (_) => toggleSource(),
                                  ),
                                ListTile(
                                  title: const Text('网络代理'),
                                  subtitle: Text(switch (library
                                      .preferences
                                      .proxySettings
                                      .mode) {
                                    ProxyMode.system => '环境变量代理',
                                    ProxyMode.direct => '直接连接',
                                    ProxyMode.manual =>
                                      'HTTP 代理 ${library.preferences.proxySettings.host}:${library.preferences.proxySettings.port}，重启后生效',
                                  }),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => unawaited(proxyDialog()),
                                ),
                                SwitchListTile(
                                  title: const Text('自动连播'),
                                  subtitle: const Text('一集播完自动进入下一集'),
                                  value: player.autoNext,
                                  onChanged: (v) {
                                    refresh(() => player.autoNext = v);
                                    saveSettings(autoNext: v);
                                  },
                                ),
                                ListTile(
                                  title: const Text('片头跳过秒数'),
                                  subtitle: Slider(
                                    value: introSkipSeconds.toDouble(),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    label: introSkipSeconds.toString(),
                                    onChanged: (value) => refresh(
                                      () => introSkipSeconds = value.round(),
                                    ),
                                    onChangeEnd: (value) => saveSettings(
                                      introSkipSeconds: value.round(),
                                    ),
                                  ),
                                  trailing: Text(introSkipSeconds.toString()),
                                ),
                                ListTile(
                                  title: const Text('片尾跳过秒数'),
                                  subtitle: Slider(
                                    value: outroSkipSeconds.toDouble(),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    label: outroSkipSeconds.toString(),
                                    onChanged: (value) => refresh(
                                      () => outroSkipSeconds = value.round(),
                                    ),
                                    onChangeEnd: (value) => saveSettings(
                                      outroSkipSeconds: value.round(),
                                    ),
                                  ),
                                  trailing: Text(outroSkipSeconds.toString()),
                                ),
                                ListTile(
                                  title: const Text('每行封面数'),
                                  subtitle: Slider(
                                    value: columns.toDouble(),
                                    min: 4,
                                    max: 8,
                                    divisions: 4,
                                    label: '$columns',
                                    onChangeEnd: (v) =>
                                        saveSettings(columns: v.round()),
                                    onChanged: (v) =>
                                        refresh(() => columns = v.round()),
                                  ),
                                  trailing: Text('$columns 张'),
                                ),
                                ListTile(
                                  title: const Text('海报间距'),
                                  subtitle: Slider(
                                    value: posterGap,
                                    min: 8,
                                    max: 42,
                                    onChangeEnd: (v) => saveSettings(gap: v),
                                    onChanged: (v) =>
                                        refresh(() => posterGap = v),
                                  ),
                                  trailing: Text('${posterGap.round()}'),
                                ),
                                SwitchListTile(
                                  title: const Text('背景随推荐变化'),
                                  value: showBackdrop,
                                  onChanged: (v) {
                                    refresh(() => showBackdrop = v);
                                    saveSettings(backdrop: v);
                                  },
                                ),
                                link(
                                  '导出 / 导入片库',
                                  () => unawaited(backupDialog()),
                                  icon: Icons.import_export,
                                ),
                                link(
                                  '下载任务',
                                  () => unawaited(downloadsDialog()),
                                  icon: Icons.download_outlined,
                                ),
                                link(
                                  '用户资料',
                                  () => unawaited(profilesDialog()),
                                  icon: Icons.person_outline,
                                ),
                                link(
                                  '诊断信息',
                                  () => unawaited(diagnosticsDialog()),
                                  icon: Icons.health_and_safety_outlined,
                                ),
                                link(
                                  '检查更新',
                                  () => unawaited(updateDialog()),
                                  icon: Icons.system_update_alt,
                                ),
                                link(
                                  '远程开关诊断',
                                  () => unawaited(remoteSwitchDialog()),
                                  icon: Icons.cloud_sync_outlined,
                                ),
                                link('手机遥控', pairing, icon: Icons.phonelink),
                                link('返回发现', back, icon: Icons.arrow_back),
                              ] else ...[
                                if (entries.isEmpty &&
                                    tab != 0 &&
                                    !(usingHongguo &&
                                        (tab == 4 || tab == 5 || tab == 8)))
                                  Text(
                                    switch (tab) {
                                      1 when filterUpdates =>
                                        '当前没有可显示的更新，选择「全部」查看所有追剧',
                                      1 => '还没有追剧，在详情中选择「加入追剧」',
                                      2 => '还没有观看记录',
                                      3 => '还没有预约，在详情页选择预约',
                                      8 => '没有找到相关剧目，试试其他关键词',
                                      _ => '还没有收藏，在详情中选择「收藏本剧」',
                                    },
                                    style: const TextStyle(
                                      color: Colors.white70,
                                    ),
                                  ),
                                Wrap(
                                  spacing: posterGap * s,
                                  runSpacing: 20 * s,
                                  children: [
                                    for (final (i, d) in visible.indexed)
                                      poster(
                                        d,
                                        i,
                                        tileScale,
                                        followUpdate: updates[d.id],
                                        followLoading: checking.contains(d.id),
                                        followFailed: failedChecks.contains(
                                          d.id,
                                        ),
                                      ),
                                  ],
                                ),
                                if (visible.length < entries.length)
                                  link(
                                    '加载更多',
                                    () => refresh(
                                      () => visibleCards += _cardBatch,
                                    ),
                                    icon: Icons.expand_more,
                                  ),
                                if (splitSearch) ...[
                                  const SizedBox(height: 24),
                                  const Text('本地片库', style: _heading),
                                  const SizedBox(height: 12),
                                  if (localMatches.isEmpty)
                                    const Text('没有找到相关本地剧目'),
                                  Wrap(
                                    spacing: posterGap * s,
                                    runSpacing: 20 * s,
                                    children: [
                                      for (final (i, d) in localMatches.indexed)
                                        poster(
                                          d,
                                          i + entries.length,
                                          tileScale,
                                        ),
                                    ],
                                  ),
                                ],
                                if (tab == 0 && hot.isEmpty && !loadingHome)
                                  for (final shelf
                                      in catalog.boards.entries.skip(1)) ...[
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top: 42 * s,
                                        bottom: 16 * s,
                                      ),
                                      child: Text(
                                        shelf.key,
                                        style: TextStyle(
                                          fontSize: 27 * s,
                                          height: 1.35,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    Wrap(
                                      spacing: posterGap * s,
                                      runSpacing: 20 * s,
                                      children: [
                                        for (final (i, d)
                                            in shelf.value.indexed)
                                          poster(
                                            _BrowseCard.local(d),
                                            i,
                                            tileScale,
                                            shelf: shelf.key,
                                          ),
                                      ],
                                    ),
                                  ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Align(alignment: Alignment.topCenter, child: header(s)),
            ],
          ),
        );
      },
    );
  }
}
