part of 'main.dart';

extension _SearchPanel on _LoungeState {
  Widget searchStatus(bool empty) {
    if (feed.loading.isNotEmpty) {
      return feedNotice('正在加载红果榜单，已完成 ${feed.loaded.length} / 8', null);
    }
    if (feed.failed.isNotEmpty) {
      return feedNotice(
        '有 ${feed.failed.length} 个榜单暂时不可用，结果可能不完整',
        () => unawaited(feed.retryFailed()),
      );
    }
    if (feed.cards.isEmpty && empty) {
      return feedNotice('红果榜单暂无剧目', () => unawaited(feed.loadAll(refresh: true)));
    }
    return empty ? const Text('八个榜单中没有找到相关剧目') : const SizedBox.shrink();
  }

  Widget searchPanel(double s) {
    final popular = usingHongguo
        ? feed.cardsFor(_hotRank).map((d) => d.title)
        : catalog.boards.values.first.map((d) => d.title);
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
            hintText: usingHongguo ? '搜索剧名、红果剧号或官网详情链接' : '搜索剧名或拼音首字母',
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
        if (search.text.isEmpty && popular.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: 12 * s),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '热搜   ',
                  style: TextStyle(fontSize: 18 * s, color: Colors.white70),
                ),
                for (final title in popular.take(4))
                  link(
                    title,
                    () => refresh(() => search.text = title),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
