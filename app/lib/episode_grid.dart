part of 'main.dart';

/// Keep the synopsis and all episode rows on one scroll surface.
class _EpisodeGrid extends StatefulWidget {
  const _EpisodeGrid({
    super.key,
    required this.header,
    required this.count,
    required this.initial,
    required this.active,
    required this.scale,
    this.online = false,
    required this.itemBuilder,
  });
  final Widget header;
  final int count, initial;
  final bool active;
  final double scale;
  final bool online;
  final Widget Function(int, FocusNode) itemBuilder;
  @override
  State<_EpisodeGrid> createState() => _EpisodeGridState();
}

class _EpisodeGridState extends State<_EpisodeGrid> {
  final _scroll = ScrollController();
  final _header = GlobalKey();
  final _nodes = <int, FocusNode>{};
  static const _columns = 3;
  double get _height => 78 * widget.scale;

  @override
  void initState() {
    super.initState();
    if (widget.active) _focusAfterLayout();
  }

  @override
  void didUpdateWidget(_EpisodeGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _focusAfterLayout();
  }

  void _focusAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active) _focus(widget.initial);
    });
  }

  void _focus(int index) {
    final header = _header.currentContext?.size?.height;
    final position = _scroll.position;
    // The padded header may be outside the viewport after a long jump.
    if (header != null) _headerHeight = header;
    final top =
        22 * widget.scale +
        _headerHeight +
        (index ~/ _columns) * (_height + 12);
    final bottom = top + _height;
    final offset = position.pixels;
    if (top < offset || bottom > offset + position.viewportDimension) {
      final target = top < offset ? top : bottom - position.viewportDimension;
      _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
    }
    final node = _nodes.putIfAbsent(index, FocusNode.new);
    node.requestFocus();
  }

  double _headerHeight = 0;

  @override
  void dispose() {
    _scroll.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final s = widget.scale;
      return CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: box.maxWidth * .048,
              vertical: 22 * s,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: KeyedSubtree(key: _header, child: widget.header),
                ),
                SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: _columns,
                    mainAxisExtent: _height,
                    crossAxisSpacing: 14 * s,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: widget.count,
                  itemBuilder: (context, i) {
                    final node = _nodes.putIfAbsent(i, FocusNode.new);
                    return CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.home): () =>
                            _focus(0),
                        const SingleActivator(LogicalKeyboardKey.end): () =>
                            _focus(widget.count - 1),
                        if (i >= _columns)
                          const SingleActivator(
                            LogicalKeyboardKey.arrowUp,
                          ): () =>
                              _focus(i - _columns),
                        if (i ~/ _columns < (widget.count - 1) ~/ _columns)
                          const SingleActivator(
                            LogicalKeyboardKey.arrowDown,
                          ): () =>
                              _focus((i + _columns).clamp(0, widget.count - 1)),
                      },
                      child: widget.itemBuilder(i, node),
                    );
                  },
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 18 * s),
                    child: Text(
                      widget.online
                          ? '在线短片  ·  Blender Open Movies  ·  CC BY'
                          : '离线演示  ·  各剧共用三段原创风景样片',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
