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
const _muted = Color(0xffaaa9b1);

Widget _photo(
  Drama d, {
  int width = 420,
  Alignment alignment = Alignment.center,
}) => Image.asset(
  'assets/posters/${d.id}.jpg',
  fit: BoxFit.cover,
  alignment: alignment,
  cacheWidth: width,
  excludeFromSemantics: true,
  errorBuilder: (_, _, _) => const ColoredBox(
    color: panel,
    child: Center(child: Icon(Icons.movie_outlined)),
  ),
);

BoxDecoration _glass(double r) => BoxDecoration(
  borderRadius: BorderRadius.circular(r),
  border: Border.all(color: const Color(0x42ffffff)),
  gradient: const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x22ffffff), Color(0x0affffff)],
  ),
  boxShadow: const [
    BoxShadow(color: Color(0x19000000), blurRadius: 14, offset: Offset(0, 6)),
  ],
);

extension _Discover on _LoungeState {
  List<Drama> get recent {
    final history = library.progress.keys.toList().reversed;
    final shows = {
      for (final d in catalog.items)
        for (final e in d.episodes) e.id: d,
    };
    return history.map((id) => shows[id]).whereType<Drama>().toSet().toList();
  }

  Episode resumeEpisode(Drama d) {
    for (final id in library.progress.keys.toList().reversed) {
      for (final e in d.episodes) {
        if (e.id == id) return e;
      }
    }
    return d.episodes.first;
  }

  Widget ambient(Drama d) => Stack(
    fit: StackFit.expand,
    children: [
      if (showBackdrop) ...[
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: 36,
            sigmaY: 36,
            tileMode: ui.TileMode.clamp,
          ),
          child: _photo(d, width: 96, alignment: const Alignment(0, -.45)),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xa40c0e11),
                Color(0xc61c0e08),
                Color(0xf8090504),
                Color(0xff050403),
              ],
              stops: [0, .52, .88, 1],
            ),
          ),
        ),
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
    bool large = false,
    bool glass = true,
    Key? key,
  }) => DecoratedBox(
    decoration: glass ? _glass(40 * s) : const BoxDecoration(),
    child: TextButton(
      key: key,
      autofocus: focus,
      onPressed: tap,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const StadiumBorder(),
        backgroundColor: active ? Colors.white : null,
        foregroundColor: active
            ? Colors.black
            : large
            ? Colors.white
            : _muted,
      ),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Icon(
                icon,
                size: (large ? 20 : 18) * s,
                color: large ? Colors.white : const Color(0xffdddde2),
              ),
            if (icon != null && label.isNotEmpty) SizedBox(width: 8 * s),
            if (label.isNotEmpty)
              Text(
                label,
                style: TextStyle(
                  fontSize: (large ? 19 : 16) * s,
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
      Icons.dashboard_rounded,
      Icons.person_outline_rounded,
      Icons.search_rounded,
      Icons.settings_outlined,
    ];
    return SizedBox(
      height: 121 * s,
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

  Widget spotlight(double s, List<Drama> features) {
    final d = features[feature % features.length];
    void step(int delta) =>
        refresh(() => feature = (feature + delta) % features.length);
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
                _photo(d, width: 1280, alignment: const Alignment(0, -.3)),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xec0c0806),
                        Color(0x98150905),
                        Color(0x39130b06),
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
                        Color(0x1d000000),
                        Color(0xba090504),
                      ],
                      stops: [0, .4, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  top: 26 * s,
                  child: Text(
                    d.title,
                    style: TextStyle(
                      fontSize: 30 * s,
                      height: 1.34,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  top: 77 * s,
                  child: Text(
                    '共 ${d.episodes.length} 集 · ${d.genre}',
                    style: TextStyle(
                      fontSize: 15 * s,
                      color: Colors.white.withValues(alpha: .84),
                    ),
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  top: 113 * s,
                  right: 90 * s,
                  child: Text(
                    d.summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15 * s,
                      height: 1.55,
                      color: const Color(0xd0ffffff),
                    ),
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  top: 167 * s,
                  width: 106 * s,
                  height: 45 * s,
                  child: pill(
                    s,
                    '播放',
                    () => watch(d, resumeEpisode(d)),
                    icon: Icons.play_arrow_rounded,
                    large: true,
                  ),
                ),
                Positioned(
                  left: 147 * s,
                  top: 167 * s,
                  width: 106 * s,
                  height: 45 * s,
                  child: pill(
                    s,
                    '详情',
                    () => openDetail(d),
                    icon: Icons.info_outline_rounded,
                    large: true,
                    focus: true,
                  ),
                ),
                Positioned(
                  left: 27 * s,
                  top: 220 * s,
                  child: Text(
                    '共 ${d.episodes.length} 集',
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
                          onTap: () => refresh(() => feature = i),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.6 * s,
                              vertical: 12 * s,
                            ),
                            child: Container(
                              width: (feature == i ? 17 : 6) * s,
                              decoration: BoxDecoration(
                                color: feature == i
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
                      label: '推荐 ${feature + 1} / ${features.length}',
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

  Widget poster(Drama d, int index, double s) {
    final time = library.progress[resumeEpisode(d).id] ?? 0;
    return SizedBox(
      width: 160 * s,
      child: TextButton(
        key: ValueKey(d.id),
        onPressed: () => openDetail(d),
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
                    _photo(d),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xb5080402)],
                          stops: [.46, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 6 * s,
                      right: 6 * s,
                      bottom: 32 * s,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          d.title,
                          style: TextStyle(
                            fontFamily: 'KaiTi',
                            fontSize: 32 * s,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1 * s,
                            color: index.isOdd
                                ? const Color(0xffffdfa4)
                                : Colors.white,
                            shadows: const [
                              Shadow(
                                blurRadius: 6,
                                color: Colors.black,
                                offset: Offset(1, 2),
                              ),
                            ],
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
                          time > 0
                              ? '续播 ${_time(time)}'
                              : '共 ${d.episodes.length} 集',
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
            Text(
              '${tab == 5 ? "${index + 1}   " : ""}${d.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12 * s, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget browse() {
    final genres = ['全部', ...catalog.items.map((d) => d.genre).toSet()];
    final features = [...catalog.items];
    final lantern = features.indexWhere((d) => d.id == 'lantern');
    if (lantern > 1) features.insert(1, features.removeAt(lantern));
    final slides = features.take(6).toList();
    final selected = slides[feature % slides.length];
    final newest = catalog.boards['新剧速递'] ?? catalog.items;
    final entries = switch (tab) {
      1 =>
        catalog.items.where((d) => library.following.contains(d.id)).toList(),
      2 => recent,
      3 => catalog.items.where((d) => library.reserved.contains(d.id)).toList(),
      4 => newest,
      5 => catalog.boards.values.elementAt(board),
      6 =>
        catalog.items
            .where((d) => category == 0 || d.genre == genres[category])
            .toList(),
      7 =>
        catalog.items.where((d) => library.favorites.contains(d.id)).toList(),
      8 => catalog.search(search.text),
      _ => [
        ...catalog.items.where((d) => d != selected).take(5),
        selected,
        ...catalog.items.where((d) => d != selected).skip(5),
      ],
    };
    return LayoutBuilder(
      builder: (context, box) {
        final s = box.maxWidth / 1264;
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.12,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ambient(selected),
              Column(
                children: [
                  header(s),
                  Expanded(
                    child: Scrollbar(
                      thumbVisibility: true,
                      controller: scroll,
                      child: SingleChildScrollView(
                        controller: scroll,
                        padding: EdgeInsets.fromLTRB(
                          60.5 * s,
                          0,
                          60.5 * s,
                          36 * s,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (tab == 0) spotlight(s, slides),
                            if (tab == 5 || tab == 6)
                              Wrap(
                                spacing: 6,
                                children: [
                                  for (final (i, name)
                                      in (tab == 5
                                              ? catalog.boards.keys.toList()
                                              : genres)
                                          .indexed)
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
                            if (tab == 8)
                              TextField(
                                autofocus: true,
                                controller: search,
                                onChanged: (_) => refresh(() {}),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.black38,
                                  border: const OutlineInputBorder(
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(32),
                                    ),
                                  ),
                                  prefixIcon: const Icon(Icons.search),
                                  hintText: '搜索剧名或拼音首字母',
                                  suffixIcon: IconButton(
                                    onPressed: () => refresh(search.clear),
                                    icon: const Icon(Icons.clear),
                                  ),
                                ),
                              ),
                            if (tab == 7)
                              Wrap(
                                children: [
                                  link('我的追剧', () => navigate(1)),
                                  link('已预约的剧', () => navigate(3)),
                                  link('观看历史', () => navigate(2)),
                                ],
                              ),
                            Padding(
                              padding: EdgeInsets.only(
                                top: 19 * s,
                                bottom: 11 * s,
                              ),
                              child: Text(
                                switch (tab) {
                                  0 => '热门剧',
                                  1 => '我的追剧',
                                  3 => '已预约的剧',
                                  5 => catalog.boards.keys.elementAt(board),
                                  7 => '我的收藏',
                                  8 => '搜索结果',
                                  _ => _tabs[tab],
                                },
                                style: TextStyle(
                                  fontSize: 27 * s,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (tab == 9) ...[
                              SwitchListTile(
                                title: const Text('背景随推荐变化'),
                                value: showBackdrop,
                                onChanged: (v) =>
                                    refresh(() => showBackdrop = v),
                              ),
                              link('手机遥控', pairing, icon: Icons.phonelink),
                              link('返回发现', back, icon: Icons.arrow_back),
                            ] else ...[
                              if (entries.isEmpty)
                                Text(
                                  switch (tab) {
                                    1 => '还没有追剧，在详情中选择「加入追剧」',
                                    2 => '还没有观看记录',
                                    3 => '还没有预约，离线片库暂无上线排期',
                                    8 => '没有找到相关剧目，试试其他关键词',
                                    _ => '还没有收藏，在详情中选择「收藏本剧」',
                                  },
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              Wrap(
                                spacing: 31.4 * s,
                                runSpacing: 20 * s,
                                children: [
                                  for (final (i, d) in entries.indexed)
                                    poster(d, i, s),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
