part of 'main.dart';

const _tabs = ['精选', '榜单', '搜索', '收藏', '预约'];
const _heading = TextStyle(
  fontSize: 21,
  fontWeight: FontWeight.w700,
  letterSpacing: 1,
);
String _time(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

extension _Screens on _LoungeState {
  Widget link(
    String label,
    VoidCallback? action, {
    bool selected = false,
    bool focus = false,
    IconData? icon,
    Key? key,
  }) => TextButton(
    key: key,
    autofocus: focus,
    onPressed: action,
    style: TextButton.styleFrom(
      backgroundColor: selected ? accent.withValues(alpha: .16) : null,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)],
        Text(
          label,
          style: TextStyle(color: selected ? accent : null, fontSize: 16),
        ),
      ],
    ),
  );

  Widget art(Drama d, Widget child) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: CustomPaint(painter: Cover(catalog.items.indexOf(d)), child: child),
  );
  Widget hero(Drama d, {bool full = false}) => art(
    d,
    Container(
      width: double.infinity,
      padding: const EdgeInsets.all(25),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xf4091120), Color(0x99091120), Colors.transparent],
          stops: [0, .52, 1],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${full ? d.genre : '今日推荐   /   ${d.genre}'}    ·    全 ${d.episodes.length} 集',
            style: const TextStyle(color: accent, letterSpacing: 1),
          ),
          const SizedBox(height: 10),
          Text(
            d.title,
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width * .54).clamp(
                235,
                530,
              ),
            ),
            child: Text(
              d.summary,
              style: const TextStyle(height: 1.65, color: Color(0xd7ffffff)),
            ),
          ),
          const SizedBox(height: 15),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!full) ...[
                FilledButton.icon(
                  autofocus: true,
                  onPressed: () => openDetail(d),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('查看剧集'),
                ),
                link(
                  '换一部',
                  () => refresh(() {
                    feature = (feature + 1) % catalog.items.length;
                  }),
                  icon: Icons.refresh,
                ),
              ] else ...[
                link(
                  library.favorites.contains(d.id) ? '已收藏' : '收藏本剧',
                  () => toggle(d, true),
                  selected: library.favorites.contains(d.id),
                  icon: Icons.favorite_outline,
                ),
                link(
                  library.reserved.contains(d.id) ? '已预约' : '预约本剧',
                  () => toggle(d, false),
                  selected: library.reserved.contains(d.id),
                  icon: Icons.notifications_none,
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );

  Widget browse() {
    final entries = switch (tab) {
      1 => catalog.boards.values.elementAt(board),
      2 => catalog.search(search.text),
      3 =>
        catalog.items.where((d) => library.favorites.contains(d.id)).toList(),
      4 => catalog.items.where((d) => library.reserved.contains(d.id)).toList(),
      _ => catalog.items,
    };
    return LayoutBuilder(
      builder: (context, box) {
        final gap = box.maxWidth >= 800 ? 32.0 : 14.0;
        final cols = (box.maxWidth / 215).floor().clamp(1, 5);
        final tile = (box.maxWidth - gap * 2 - 14 * (cols - 1)) / cols;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(right: 16),
                      child: Text(
                        '✦ 星屿剧场',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 20,
                          color: accent,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    for (int i = 0; i < _tabs.length; i++)
                      link(_tabs[i], () => navigate(i), selected: tab == i),
                    link(
                      connected ? '遥控中' : '手机遥控',
                      pairing,
                      icon: Icons.phonelink_ring,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (tab == 0) hero(catalog.items[feature]),
                      if (tab == 1)
                        Wrap(
                          children: [
                            for (int i = 0; i < catalog.boards.length; i++)
                              link(
                                catalog.boards.keys.elementAt(i),
                                () => refresh(() => board = i),
                                selected: board == i,
                              ),
                          ],
                        ),
                      if (tab == 2)
                        TextField(
                          controller: search,
                          onChanged: (_) => refresh(() {}),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: '输入片名、拼音或题材',
                            suffixIcon: IconButton(
                              onPressed: () => refresh(search.clear),
                              icon: const Icon(Icons.clear),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 22, bottom: 14),
                        child: Text(
                          [
                            '全部短剧',
                            catalog.boards.keys.elementAt(board),
                            '搜索结果',
                            '我的收藏',
                            '我的预约',
                          ][tab],
                          style: _heading,
                        ),
                      ),
                      if (entries.isEmpty)
                        Text(
                          tab == 2 ? '没有找到相关剧目，试试其他关键词' : '暂无内容，可在剧集详情中添加',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      Wrap(
                        spacing: 14,
                        runSpacing: 16,
                        children: [
                          for (final (i, d) in entries.indexed)
                            SizedBox(
                              width: tile,
                              child: TextButton(
                                key: ValueKey(d.id),
                                onPressed: () => openDetail(d),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.all(5),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    art(
                                      d,
                                      const AspectRatio(aspectRatio: 1.72),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '${tab == 1 ? "${i + 1}   " : ""}${d.title}',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${d.genre}   ·   ${d.episodes.length} 集',
                                      style: const TextStyle(
                                        color: Colors.white60,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget details(Drama d) => SingleChildScrollView(
    primary: false,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        link('返回片库', back, icon: Icons.arrow_back),
        hero(d, full: true),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('选集', style: _heading),
        ),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            for (final (i, e) in d.episodes.indexed)
              link(
                '第 ${i + 1} 集   ${e.title}${(library.progress[e.id] ?? 0) > 0 ? '   续播 ${_time(library.progress[e.id]!)}' : ''}',
                () => watch(d, e),
                key: ValueKey(e.id),
                focus: i == 0,
                icon: Icons.play_circle_outline,
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          '离线演示  ·  各剧共用三段原创风景样片',
          style: TextStyle(color: Colors.white54),
        ),
      ],
    ),
  );

  Widget screen() {
    final d = detail!;
    final e = player.episode!;
    final togglePlay = player.playing ? player.pause : player.play;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): togglePlay,
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): player.next,
      },
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            player.surface,
            if (player.loading)
              const Center(child: CircularProgressIndicator()),
            if (player.error != null) Center(child: Text(player.error!)),
            Align(
              alignment: Alignment.topLeft,
              child: ColoredBox(
                color: Colors.black54,
                child: link(
                  '${d.title}   /   ${e.title}',
                  back,
                  icon: Icons.arrow_back,
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                color: Colors.black87,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (player.saveError != null) Text(player.saveError!),
                    Row(
                      children: [
                        Text(_time(player.position)),
                        Expanded(
                          child: Slider(
                            value: player.position
                                .clamp(0, player.duration)
                                .toDouble(),
                            max: player.duration.toDouble(),
                            onChanged: player.duration == 0
                                ? null
                                : (v) => player.seek(v.round()),
                          ),
                        ),
                        Text(_time(player.duration)),
                      ],
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        link('退 5 秒', () => player.seek(player.position - 5)),
                        link(
                          player.error != null
                              ? '重试'
                              : player.playing
                              ? '暂停'
                              : '播放',
                          togglePlay,
                          focus: true,
                          key: const ValueKey('playToggle'),
                          selected: true,
                        ),
                        link('进 5 秒', () => player.seek(player.position + 5)),
                        link('下一集', e == d.episodes.last ? null : player.next),
                        link('选集', back),
                        link('手机遥控', pairing),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget pairScreen() => ColoredBox(
    color: base,
    child: Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('手机遥控', style: _heading),
            const SizedBox(height: 12),
            if (remote.paired)
              const Text('手机已连接，返回即可继续观看')
            else if (remote.acceptingPair) ...[
              QrImageView(
                data: remote.pairingUrl,
                size: 205,
                backgroundColor: Colors.white,
              ),
              const SizedBox(height: 10),
              const Text('手机连接同一网络，使用浏览器扫码。二维码两分钟内有效。'),
            ] else ...[
              const Text(
                '仅在可信局域网使用。连接未经加密，选择本机地址后开启。',
                textAlign: TextAlign.center,
              ),
              if (pairingError != null)
                Text(pairingError!)
              else if (interfaces == null)
                const CircularProgressIndicator()
              else if (interfaces!.isEmpty)
                const Text('未找到可用的局域网地址')
              else
                for (final a in interfaces!)
                  link(a.address, () => bind(a), icon: Icons.wifi),
              link('刷新网络', pairing),
            ],
            if (connected) link('关闭遥控', disconnect),
            link('返回', back, focus: true, icon: Icons.arrow_back),
          ],
        ),
      ),
    ),
  );
}
