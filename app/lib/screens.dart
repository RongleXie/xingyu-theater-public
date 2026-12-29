part of 'main.dart';

const _heading = TextStyle(
  fontSize: 21,
  fontWeight: FontWeight.w700,
  letterSpacing: 1,
);
String _time(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

class _SeekBar extends StatefulWidget {
  const _SeekBar(this.player, {this.onDragStart, this.onDragEnd, super.key});
  final Playback player;
  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final duration = player.duration;
    final seconds = (_drag ?? player.position).clamp(0, duration);
    return Row(
      children: [
        Text(_time(seconds.round())),
        Expanded(
          child: Slider(
            value: seconds.toDouble(),
            max: duration.toDouble(),
            semanticFormatterCallback: (value) =>
                '${_time(value.round())} / ${_time(duration)}',
            onChangeStart: duration == 0
                ? null
                : (_) => widget.onDragStart?.call(),
            onChanged: duration == 0 ? null : (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              setState(() => _drag = null);
              widget.onDragEnd?.call();
              unawaited(player.seek(v.round()));
            },
          ),
        ),
        Text(_time(duration)),
      ],
    );
  }
}

extension _Screens on _LoungeState {
  Widget link(
    String label,
    VoidCallback? action, {
    bool selected = false,
    bool focus = false,
    FocusNode? focusNode,
    IconData? icon,
    Key? key,
  }) => TextButton(
    key: key,
    autofocus: focus,
    focusNode: focusNode,
    onPressed: action,
    style: TextButton.styleFrom(
      backgroundColor: selected ? accent.withValues(alpha: .16) : null,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: selected ? accent : null, fontSize: 16),
          ),
        ),
      ],
    ),
  );

  Widget details(Drama d) => LayoutBuilder(
    builder: (context, box) {
      final s = (box.maxWidth / 1264).clamp(.7, 1.6);
      final next = resumeEpisode(d);
      final resumeSeconds = library.progress[next.id] ?? 0;
      final returned = d.episodes.indexWhere((e) => e.id == lastPlayedId);
      final following = library.following.contains(d.id);
      final favorite = library.favorites.contains(d.id);
      final reserved = library.reserved.contains(d.id);
      return Stack(
        fit: StackFit.expand,
        children: [
          ambient(d),
          _EpisodeGrid(
            key: ValueKey(d.id),
            scale: s,
            online: d.isOnline,
            count: d.episodes.length,
            active: !watching,
            initial: returned >= 0 ? returned : d.episodes.indexOf(next),
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  children: [
                    link('返回片库', back, icon: Icons.arrow_back),
                    if (d.isOnline)
                      link(
                        '来源与许可',
                        () => showCredits(d),
                        icon: Icons.info_outline,
                      ),
                  ],
                ),
                SizedBox(height: 18 * s),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14 * s),
                      child: SizedBox(
                        width: box.maxWidth * .19,
                        height: box.maxWidth * .253,
                        child: _PosterArt(
                          d,
                          proxySettings: library.preferences.proxySettings,
                        ),
                      ),
                    ),
                    SizedBox(width: 34 * s),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.title,
                            style: TextStyle(
                              fontSize: 34 * s,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 10 * s),
                          Text(
                            '共 ${d.episodes.length} 集 · ${d.genre}',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 17 * s,
                            ),
                          ),
                          if (d.isOnline) ...[
                            SizedBox(height: 8 * s),
                            const Text(
                              _attribution,
                              style: TextStyle(color: Color(0xffffdcb5)),
                            ),
                          ],
                          SizedBox(height: 20 * s),
                          Text(
                            d.summary,
                            style: TextStyle(
                              height: 1.65,
                              fontSize: 17 * s,
                              color: const Color(0xddffffff),
                            ),
                          ),
                          if (d.seasons.length > 1) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final season in d.seasons)
                                  link(
                                    season.upcoming
                                        ? '${season.label} · 待上线'
                                        : season.label,
                                    season.upcoming || season.episodes.isEmpty
                                        ? null
                                        : () => openSeason(d, season),
                                    selected: season.id == d.seasonId,
                                  ),
                              ],
                            ),
                          ],
                          if (d.playLines.length > 1) ...[
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                for (final line in d.playLines)
                                  link(
                                    line.label,
                                    () => unawaited(player.selectLine(line.id)),
                                    selected:
                                        player.selectedLineId == line.id ||
                                        (player.selectedLineId == 'default' &&
                                            line.id == d.playLines.first.id),
                                  ),
                              ],
                            ),
                            if (player.lineError case final lineError?)
                              Text(
                                lineError,
                                style: const TextStyle(
                                  color: Colors.orangeAccent,
                                ),
                              ),
                          ],
                          SizedBox(height: 24 * s),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (resumeSeconds > 0) ...[
                                link(
                                  '继续观看 ${_time(resumeSeconds)}',
                                  () => watch(d, next),
                                  icon: Icons.play_arrow_rounded,
                                  key: const ValueKey('continueWatching'),
                                  selected: true,
                                ),
                                link(
                                  '从头播放',
                                  () => watch(
                                    d,
                                    d.episodes.first,
                                    startOver: true,
                                  ),
                                  icon: Icons.replay_rounded,
                                  key: const ValueKey('restartEpisode'),
                                ),
                              ],
                              link(
                                following ? '已追剧' : '加入追剧',
                                () => persist(
                                  library.setFollowing(d.id, !following),
                                ),
                                icon: following ? Icons.done : Icons.add,
                                selected: following,
                              ),
                              link(
                                favorite ? '已收藏' : '收藏本剧',
                                () => persist(
                                  library.setFavorite(d.id, !favorite),
                                ),
                                icon: Icons.favorite_outline,
                                selected: favorite,
                              ),
                              link(
                                reserved ? '已预约' : '预约本剧',
                                () => persist(
                                  library.setReservation(d.id, !reserved),
                                ),
                                icon: Icons.notifications_none,
                                selected: reserved,
                              ),
                              if (d.isOnline)
                                link(
                                  '下载本集',
                                  () => unawaited(
                                    downloadEpisode(
                                      d,
                                      d.sourceId == 'hongguo'
                                          ? d.episodes.first
                                          : next,
                                    ),
                                  ),
                                  icon: Icons.download_outlined,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 26 * s),
                Row(
                  children: [
                    const Text('选集', style: _heading),
                    const SizedBox(width: 14),
                    Text(
                      '共 ${d.episodes.length} 集',
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16 * s),
              ],
            ),
            itemBuilder: (i, node) {
              final e = d.episodes[i];
              return Semantics(
                label:
                    '第 ${i + 1} 集，${e.title}，${(library.progress[e.id] ?? 0) > 0 ? '续播 ${_time(library.progress[e.id]!)}' : '从头播放'}',
                button: true,
                child: TextButton(
                  key: ValueKey(e.id),
                  focusNode: node,
                  onPressed: () => watch(d, e),
                  style: TextButton.styleFrom(
                    backgroundColor: e == next
                        ? const Color(0x384c4038)
                        : Colors.white10,
                    side: e == next
                        ? const BorderSide(color: Colors.white38)
                        : null,
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '第 ${i + 1} 集   ${e.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18 * s,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if ((library.progress[e.id] ?? 0) > 0)
                        Text(
                          '续播 ${_time(library.progress[e.id]!)}',
                          style: TextStyle(
                            fontSize: 14 * s,
                            color: Colors.white70,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      );
    },
  );
  Widget speedControl() => PopupMenuButton<double>(
    tooltip: '播放倍速',
    enabled: !player.loading && !player.speedPending,
    initialValue: player.speedNotice == null ? player.speed : null,
    onSelected: player.changeSpeed,
    itemBuilder: (_) => [
      for (final speed in Playback.speeds)
        CheckedPopupMenuItem(
          value: speed,
          checked: player.speedNotice == null && player.speed == speed,
          child: Text('$speed×'),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        player.speedPending || player.speedNotice != null
            ? '倍速'
            : '倍速  ${player.speed}×',
        style: const TextStyle(fontSize: 16, color: Colors.white),
      ),
    ),
  );

  Widget capabilityControl(AppCapability capability, IconData icon) => Tooltip(
    message: unsupportedCapabilityMessage(capability),
    child: link(capabilityLabel(capability), null, icon: icon),
  );

  Widget screen() {
    final d = offlineDrama ?? preview ?? detail;
    final e = player.episode;
    if (d == null || e == null) return const SizedBox.shrink();
    final offline = offlineDrama != null;
    final offlineBack = tab == 2 ? '返回最近观看' : '返回设置';
    final togglePlay = player.playing ? player.pause : player.play;
    final show = controlsVisible || !player.playing;
    final status = player.loading ? '正在准备播放…' : player.waitingNotice;
    return Listener(
      onPointerDown: (_) => revealControls(),
      onPointerHover: (_) => revealControls(),
      child: CallbackShortcuts(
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
              if (status != null)
                IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Semantics(
                          label: status,
                          liveRegion: true,
                          container: true,
                          explicitChildNodes: true,
                          child: ExcludeSemantics(
                            child: Material(
                              color: const Color(0xdd171717),
                              borderRadius: BorderRadius.circular(14),
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (player.loading) ...[
                                      const SizedBox(
                                        width: 28,
                                        height: 28,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 3,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                    ],
                                    Text(
                                      status,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (player.error case final error?)
                Center(
                  child: Semantics(
                    label: '播放失败：$error',
                    liveRegion: true,
                    container: true,
                    explicitChildNodes: true,
                    child: Material(
                      color: const Color(0xdd2b1712),
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ExcludeSemantics(child: Text(error)),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                link(
                                  '重试',
                                  player.play,
                                  key: const ValueKey('retryPlayback'),
                                  icon: Icons.refresh,
                                  focus: true,
                                ),
                                link(
                                  offline ? offlineBack : '返回详情',
                                  back,
                                  key: const ValueKey('returnPlaybackDetail'),
                                  icon: Icons.arrow_back,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (show)
                Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    // The gradient must not cover the retry buttons below it.
                    child: Align(
                      alignment: Alignment.topLeft,
                      heightFactor: 1,
                      child: link(
                        offline
                            ? '${d.title}   /   ${e.title} · 离线播放'
                            : preview == null
                            ? '${d.title}   /   ${e.title}'
                            : '${d.title}   /   红果首集试看',
                        back,
                        icon: Icons.arrow_back,
                      ),
                    ),
                  ),
                ),
              if (show && player.error == null)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Color(0x99000000),
                          Colors.black87,
                        ],
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 14,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (player.speedNotice case final notice?)
                          Text(
                            notice,
                            style: const TextStyle(color: Colors.white),
                          ),
                        _SeekBar(
                          player,
                          onDragStart: holdControls,
                          onDragEnd: revealControls,
                          key: ValueKey(player.generation),
                        ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          primary: false,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              link(
                                '退 5 秒',
                                () => player.seek(player.position - 5),
                              ),
                              link(
                                player.speedPending
                                    ? '取消倍速'
                                    : player.error != null
                                    ? '重试'
                                    : player.playing
                                    ? '暂停'
                                    : '播放',
                                player.speedPending
                                    ? player.cancelSpeedChange
                                    : togglePlay,
                                icon: player.playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                focus: true,
                                key: const ValueKey('playToggle'),
                                selected: true,
                              ),
                              link(
                                '进 5 秒',
                                () => player.seek(player.position + 5),
                              ),
                              if (!offline)
                                link(
                                  '下一集',
                                  preview != null || e == d.episodes.last
                                      ? null
                                      : player.next,
                                ),
                              link(
                                offline
                                    ? offlineBack
                                    : preview == null
                                    ? '选集'
                                    : '返回详情',
                                back,
                              ),
                              speedControl(),
                              capabilityControl(
                                AppCapability.pip,
                                Icons.picture_in_picture_alt_outlined,
                              ),
                              capabilityControl(
                                AppCapability.cast,
                                Icons.cast_outlined,
                              ),
                              capabilityControl(
                                AppCapability.danmaku,
                                Icons.subtitles_outlined,
                              ),
                              link('手机遥控', pairing),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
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
