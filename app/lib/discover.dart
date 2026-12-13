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
              child: _photo(d, width: 96, alignment: const Alignment(0, -.45)),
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
      onPressed: tap,
      style:
          TextButton.styleFrom(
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

  Widget spotlight(double s, List<Drama> features) {
    final d = features[feature % features.length];
    void step(int delta) =>
        refresh(() => feature = (feature + delta) % features.length);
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
                    scale: 1.18,
                    alignment: Alignment.centerLeft,
                    child: _photo(
                      d,
                      width: 1440,
                      alignment: const Alignment(0, -.70),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0x24181410),
                          Color(0x3b9f532a),
                          Color(0x58f19e49),
                        ],
                        stops: [0, .76, 1],
                      ),
                    ),
                  ),
                ] else
                  _photo(d, width: 1280, alignment: const Alignment(0, -.2)),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xf01d1715),
                        Color(0x701a0e0b),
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
                        Color(0x91090504),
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
                      color: const Color(0xc8ffffff),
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
                      '播放',
                      () => watch(d, resumeEpisode(d)),
                      icon: Icons.play_arrow_rounded,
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
                      () => openDetail(d),
                      icon: Icons.info_outline_rounded,
                      large: true,
                      focus: true,
                    ),
                    LogicalKeyboardKey.arrowRight,
                    1,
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
                              horizontal: 2.4 * s,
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

  Widget poster(Drama d, int index, double s, {String? shelf}) {
    final time = library.progress[resumeEpisode(d).id] ?? 0;
    return SizedBox(
      width: 160 * s,
      child: TextButton(
        key: ValueKey(shelf == null ? d.id : '$shelf-${d.id}'),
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
                    _PosterArt(d),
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
          ],
        ),
      ),
    );
  }

  Widget searchPanel(double s) {
    void type(String key) {
      final text = search.text;
      final range = search.selection;
      final end = range.isValid ? range.end : text.length;
      var start = range.isValid ? range.start : text.length;
      if (key == '退格' && start == end && start > 0) {
        start -= text.substring(0, start).characters.last.length;
      }
      if (key != '退格' && text.length - (end - start) >= 100) {
        return;
      }
      final insert = key == '退格' ? '' : key;
      refresh(
        () => search.value = TextEditingValue(
          text: text.replaceRange(start, end, insert),
          selection: TextSelection.collapsed(offset: start + insert.length),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          autofocus: true,
          controller: search,
          inputFormatters: [LengthLimitingTextInputFormatter(100)],
          textInputAction: TextInputAction.search,
          onSubmitted: (q) => unawaited(persist(library.remember(q))),
          onChanged: (_) => refresh(() {}),
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.black38,
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(32)),
            ),
            prefixIcon: const Icon(Icons.search),
            hintText: '搜索剧名或拼音首字母',
            suffixIcon: IconButton(
              tooltip: '清空',
              onPressed: () => refresh(search.clear),
              icon: const Icon(Icons.clear),
            ),
          ),
        ),
        SizedBox(height: 14 * s),
        Wrap(
          spacing: 6 * s,
          runSpacing: 6 * s,
          children: [
            for (final key in [...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''), '退格'])
              SizedBox(
                width: (1143 * s - 8 * 6 * s) / 9 - .01,
                height: 42 * s,
                child: pill(
                  s,
                  key,
                  () => type(key),
                  key: ValueKey('letter-$key'),
                ),
              ),
          ],
        ),
        if (search.text.isEmpty && library.history.isNotEmpty)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '历史搜索   ',
                style: TextStyle(fontSize: 18 * s, color: Colors.white70),
              ),
              for (final q in library.history)
                link(q, () => refresh(() => search.text = q)),
              link('清空历史', () => unawaited(persist(library.clearHistory()))),
            ],
          ),
        if (search.text.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 12 * s),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '热搜   ',
                  style: TextStyle(fontSize: 18 * s, color: Colors.white70),
                ),
                for (final drama in catalog.boards.values.first.take(4))
                  link(
                    drama.title,
                    () => refresh(() => search.text = drama.title),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget browse() {
    final genres = ['全部', ...catalog.items.map((d) => d.genre).toSet()];
    final features = [...catalog.items];
    final lantern = features.indexWhere((d) => d.id == 'lantern');
    if (lantern > 1) features.insert(1, features.removeAt(lantern));
    final slides = features.take(6).toList();
    final selected = slides[feature % slides.length];
    final ranks = catalog.boards.keys.toList();
    final newest = catalog.boards['新剧榜'] ?? catalog.items;
    final entries = switch (tab) {
      1 =>
        catalog.items.where((d) => library.following.contains(d.id)).toList(),
      2 => recent,
      3 => switch (calendarFilter) {
        0 => newest,
        1 => catalog.items,
        _ =>
          catalog.items.where((d) => library.reserved.contains(d.id)).toList(),
      },
      4 => newest,
      5 => catalog.boards.values.elementAt(board),
      6 =>
        catalog.items
            .where((d) => category == 0 || d.genre == genres[category])
            .toList(),
      7 =>
        catalog.items.where((d) => library.favorites.contains(d.id)).toList(),
      8 => catalog.search(search.text),
      _ => [...catalog.items.where((d) => d != selected).take(5), selected],
    };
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
              ambient(selected),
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
                              if (tab == 0) spotlight(s, slides),
                              if (tab == 5 || tab == 6)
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
                                child: Text(
                                  switch (tab) {
                                    0 => '热门剧',
                                    1 => '我的追剧',
                                    3 => [
                                      '下一季预告 · 离线示例',
                                      '已上线剧目',
                                      '已预约的剧',
                                    ][calendarFilter],
                                    5 => ranks[board],
                                    7 => '我的收藏',
                                    8 => '搜索结果',
                                    _ => _tabs[tab],
                                  },
                                  style: TextStyle(
                                    fontSize: 27 * s,
                                    color: Colors.white,
                                    height: 1.35,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (tab == 9) ...[
                                const Text('界面与播放', style: _heading),
                                SwitchListTile(
                                  title: const Text('自动连播'),
                                  subtitle: const Text('一集播完自动进入下一集'),
                                  value: player.autoNext,
                                  onChanged: (v) {
                                    refresh(() => player.autoNext = v);
                                    saveSettings();
                                  },
                                ),
                                ListTile(
                                  title: const Text('每行封面数'),
                                  subtitle: Slider(
                                    value: columns.toDouble(),
                                    min: 4,
                                    max: 8,
                                    divisions: 4,
                                    label: '$columns',
                                    onChangeEnd: (_) => saveSettings(),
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
                                    onChangeEnd: (_) => saveSettings(),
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
                                    saveSettings();
                                  },
                                ),
                                link('手机遥控', pairing, icon: Icons.phonelink),
                                link('返回发现', back, icon: Icons.arrow_back),
                              ] else ...[
                                if (entries.isEmpty)
                                  Text(
                                    switch (tab) {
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
                                    for (final (i, d) in entries.indexed)
                                      poster(d, i, tileScale),
                                  ],
                                ),
                                if (tab == 0)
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
                                            d,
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
