part of 'main.dart';

const _onlineTab = 10;
const _hongguoTab = 11;
const _attribution = 'Blender Studio / Blender Foundation  ·  CC BY';

extension _OnlinePanel on _LoungeState {
  void openOnline() {
    if (!canAccessSource('blender')) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('当前用户没有权限访问在线片库')));
      return;
    }
    navigate(_onlineTab);
    unawaited(loadOnline());
  }

  Future<void> loadOnline() async {
    if (onlineLoading) return;
    final request = ++catalogRequest;
    refresh(() {
      onlineLoading = true;
      onlineFailed = false;
    });
    try {
      final shows =
          await (sourceResolver.adapter('blender')?.list() ??
              widget.source.load());
      if (!mounted || request != catalogRequest) return;
      // Preserve an open online collection. A phone can start an offline
      // episode during the first load, and mergeOnline keeps its IDs intact.
      if (detail?.isOnline != true) {
        final updated = widget.catalog.mergeOnline(shows);
        player.updateCatalog(updated);
        catalog = updated;
        category = 0;
      }
    } catch (_) {
      if (!mounted || request != catalogRequest) return;
      onlineFailed = true;
    }
    if (mounted && request == catalogRequest) {
      refresh(() => onlineLoading = false);
    }
  }

  Widget onlinePanel() => LayoutBuilder(
    builder: (context, box) {
      final all = catalog.items.where((d) => d.isOnline);
      final entries = catalog
          .search(onlineSearch.text)
          .where((d) => d.isOnline);
      final width = box.maxWidth * .904;
      final columns = width >= 840
          ? 3
          : width >= 520
          ? 2
          : 1;
      final cardWidth = (width - 18 * (columns - 1)) / columns;
      return FocusScope(
        autofocus: true,
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: box.maxWidth * .048,
            vertical: 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  link('返回发现', back, icon: Icons.arrow_back),
                  const Spacer(),
                  link(
                    onlineFailed ? '重试' : '刷新',
                    onlineLoading ? null : loadOnline,
                    icon: Icons.refresh,
                    key: const ValueKey('onlineReload'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                '在线片库',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 32),
              ),
              const SizedBox(height: 6),
              const Text(
                'Blender Open Movies  ·  完整短片  ·  署名许可 CC BY',
                style: TextStyle(color: Color(0xffffdcb5)),
              ),
              const SizedBox(height: 20),
              if (onlineLoading) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 16),
                Text(all.isEmpty ? '加载中' : '正在刷新，可继续浏览上次获取的片单'),
              ],
              if (!onlineLoading || all.isNotEmpty) ...[
                if (onlineFailed)
                  Text(
                    all.isEmpty ? '暂时无法连接在线片库' : '刷新失败，仍显示上次获取的片单',
                    style: const TextStyle(color: Color(0xffffc591)),
                  ),
                if (all.isEmpty && !onlineFailed) const Text('当前没有可播放的在线短片'),
                if (all.isNotEmpty) ...[
                  TextField(
                    controller: onlineSearch,
                    inputFormatters: [LengthLimitingTextInputFormatter(100)],
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => refresh(() {}),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.white10,
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(32)),
                      ),
                      prefixIcon: const Icon(Icons.search),
                      hintText: '搜索合集、短片原名或拼音首字母',
                      suffixIcon: IconButton(
                        tooltip: '清空',
                        onPressed: () => refresh(onlineSearch.clear),
                        icon: const Icon(Icons.clear),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (entries.isEmpty) const Text('没有找到匹配的在线短片'),
                  Wrap(
                    spacing: 18,
                    runSpacing: 18,
                    children: [
                      for (final (i, d) in entries.indexed)
                        SizedBox(
                          width: cardWidth - .1,
                          child: TextButton(
                            key: ValueKey(d.id),
                            autofocus: i == 0,
                            clipBehavior: Clip.antiAlias,
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              backgroundColor: Colors.white10,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            onPressed: () => openDetail(d),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      _photo(
                                        d,
                                        width: 720,
                                        proxySettings:
                                            library.preferences.proxySettings,
                                      ),
                                      const DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              Colors.black87,
                                            ],
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 18,
                                        bottom: 12,
                                        right: 18,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                d.title,
                                                style: _heading,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            Text('${d.episodes.length} 部'),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    d.episodes
                                        .map((e) => e.title)
                                        .join('  ·  '),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      height: 1.5,
                                      color: Colors.white70,
                                    ),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      );
    },
  );

  void showCredits(Drama d) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Blender Open Movies'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(_attribution),
            const Text('影片按原片播放。封面按版面裁切，合集由星屿剧场编排。'),
            for (final e in d.episodes) ...[
              const SizedBox(height: 16),
              Text(
                e.originalTitle ?? e.title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (e.sourceUrl != null)
                SelectableText(
                  e.sourceUrl.toString(),
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
