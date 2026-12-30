part of 'main.dart';

String _downloadStateLabel(DownloadState state) => switch (state) {
  DownloadState.queued => '等待下载',
  DownloadState.downloading => '下载中',
  DownloadState.paused => '已暂停',
  DownloadState.failed => '下载失败',
  DownloadState.completed => '已完成',
};

String _downloadName(DownloadJob job) {
  final name = [
    job.title,
    job.episodeTitle,
  ].where((text) => text.isNotEmpty).join(' · ');
  return name.isEmpty ? job.episodeId : name;
}

class _DownloadRowFocus {
  final primary = FocusNode();
  final delete = FocusNode();

  bool get hasFocus => primary.hasFocus || delete.hasFocus;

  void dispose() {
    primary.dispose();
    delete.dispose();
  }
}

enum _DownloadSort { original, activity }

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({
    required this.lounge,
    required this.store,
    required this.profile,
    required this.completed,
    required this.completedOnly,
    required this.currentOwner,
  });

  final _LoungeState lounge;
  final DownloadStore store;
  final ProfileStore profile;
  final List<DownloadJob> completed;
  final bool completedOnly;
  final bool Function() currentOwner;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  static const _rowExtent = 76.0;
  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  final _closeFocus = FocusNode();
  final _scroll = ScrollController();
  final _rowFocus = <String, _DownloadRowFocus>{};
  final _arrivalIds = <String>[];
  final _activityIds = <String>[];
  late final Listenable _changes;
  List<DownloadJob> _authorizedJobs = const [];
  List<DownloadJob> _rows = const [];
  Set<String> _allowedIds = const {};
  DownloadState? _filter;
  _DownloadSort _sort = _DownloadSort.original;
  String? _initialFocusId;
  late final bool _initialEmpty;
  PopupRoute<dynamic>? _dropdownRoute;
  int _focusRequest = 0;
  int _authorizationRevision = 0;

  @override
  void initState() {
    super.initState();
    _synchronize(captureActivity: true);
    _initialEmpty = _rows.isEmpty;
    if (!_initialEmpty) _initialFocusId = _rows.first.id;
    _changes = Listenable.merge([
      if (!widget.completedOnly) widget.store,
      widget.profile,
      widget.lounge.player.progressChanges,
    ])..addListener(_refresh);
    _query.addListener(_refresh);
  }

  bool _matches(DownloadJob job, String query) {
    if (query.isEmpty) return true;
    final texts = widget.completedOnly
        ? [
            job.title.isEmpty ? '已下载剧集' : job.title,
            job.episodeTitle.isEmpty ? job.episodeId : job.episodeTitle,
          ]
        : [_downloadName(job)];
    return texts.any((text) => text.toLowerCase().contains(query));
  }

  // Only opening the dialog or explicitly choosing a sort reads activity
  // timestamps. Queue notifications update labels without moving survivors.
  void _synchronize({bool captureActivity = false}) {
    String? focusedId;
    var deleteFocused = false;
    final previousIds = [for (final job in _rows) job.id];
    for (final id in previousIds) {
      final focus = _rowFocus[id];
      if (focus?.hasFocus != true) continue;
      focusedId = id;
      deleteFocused = focus!.delete.hasFocus;
      break;
    }
    final jobs = !widget.currentOwner()
        ? const <DownloadJob>[]
        : widget.completedOnly
        ? widget.completed
        : widget.store.jobs;
    final byId = {for (final job in jobs) job.id: job};
    _arrivalIds.removeWhere((id) => !byId.containsKey(id));
    final known = _arrivalIds.toSet();
    for (final job in jobs) {
      if (known.add(job.id)) _arrivalIds.add(job.id);
    }
    _authorizedJobs = [
      for (final id in _arrivalIds)
        if (widget.lounge._canUseDownload(
              widget.lounge._sourceFor(byId[id]!),
            ) &&
            (!widget.completedOnly || byId[id]!.completed))
          byId[id]!,
    ];
    final allowedIds = {for (final job in _authorizedJobs) job.id};
    final authorizationChanged = !setEquals(_allowedIds, allowedIds);
    if (authorizationChanged || !widget.currentOwner()) {
      // Close the owned popup before a rebuild disposes its button. Removing
      // the route from DropdownButton.dispose would run with the tree locked.
      _dismissDropdownRoute();
    }
    if (authorizationChanged) _authorizationRevision++;
    _allowedIds = allowedIds;
    if (captureActivity) {
      final positions = {
        for (var i = 0; i < _authorizedJobs.length; i++)
          _authorizedJobs[i].id: i,
      };
      final recent = [..._authorizedJobs]
        ..sort((a, b) {
          final aTime = a.updatedAt > 0 ? a.updatedAt : 0;
          final bTime = b.updatedAt > 0 ? b.updatedAt : 0;
          final activity = bTime.compareTo(aTime);
          return activity == 0
              ? positions[a.id]!.compareTo(positions[b.id]!)
              : activity;
        });
      _activityIds
        ..clear()
        ..addAll(recent.map((job) => job.id));
    } else {
      _activityIds.removeWhere((id) => !_allowedIds.contains(id));
      final captured = _activityIds.toSet();
      for (final job in _authorizedJobs) {
        if (captured.add(job.id)) _activityIds.add(job.id);
      }
    }
    final query = _query.text.trim().toLowerCase();
    final ordered = _sort == _DownloadSort.original
        ? _arrivalIds
        : _activityIds;
    _rows = [
      for (final id in ordered)
        if (_allowedIds.contains(id) &&
            (_filter == null || byId[id]!.state == _filter) &&
            _matches(byId[id]!, query))
          byId[id]!,
      // Restricted metadata is never read by search, counts or activity sort.
      if (!widget.completedOnly)
        for (final id in _arrivalIds)
          if (!_allowedIds.contains(id)) byId[id]!,
    ];
    for (final job in _rows) {
      _rowFocus.putIfAbsent(job.id, _DownloadRowFocus.new);
    }
    if (!widget.currentOwner()) {
      _restoreFocus(null, false);
      return;
    }
    if (focusedId == null) return;
    final nextIds = [for (final job in _rows) job.id];
    final oldIndex = previousIds.indexOf(focusedId);
    if (nextIds.contains(focusedId)) {
      if (nextIds.indexOf(focusedId) != oldIndex ||
          (!widget.completedOnly &&
              !_allowedIds.contains(focusedId) &&
              !deleteFocused)) {
        _restoreFocus(focusedId, deleteFocused);
      }
      return;
    }
    String? neighbor;
    for (final id in [
      ...previousIds.skip(oldIndex + 1),
      ...previousIds.take(oldIndex).toList().reversed,
    ]) {
      if (!nextIds.contains(id)) continue;
      neighbor = id;
      break;
    }
    _restoreFocus(neighbor, deleteFocused);
  }

  void _restoreFocus(String? id, bool deleteFocused) {
    final request = ++_focusRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _focusRequest) return;
      if (!widget.currentOwner()) {
        _closeFocus.requestFocus();
        return;
      }
      final index = _rows.indexWhere((job) => job.id == id);
      if (index < 0) {
        _queryFocus.requestFocus();
        return;
      }
      if (_scroll.hasClients) {
        _scroll.jumpTo(
          (index * _rowExtent).clamp(0.0, _scroll.position.maxScrollExtent),
        );
      }
      final focus = _rowFocus[id]!;
      final node =
          !widget.completedOnly && (deleteFocused || !_allowedIds.contains(id))
          ? focus.delete
          : focus.primary;
      node.requestFocus();
    });
  }

  void _refresh() {
    if (mounted) setState(_synchronize);
  }

  void _trackDropdownRoute() {
    final dialog = ModalRoute.of(context);
    PopupRoute<dynamic>? opened;
    // DropdownButton invokes onTap after pushing its popup. Accept the top
    // route immediately to inspect it while leaving the navigator unchanged.
    Navigator.of(context).popUntil((route) {
      if (route is PopupRoute<dynamic> && !identical(route, dialog)) {
        opened = route;
      }
      return true;
    });
    final route = opened;
    if (route == null) return;
    _dropdownRoute = route;
    unawaited(
      route.popped.then<void>((_) {
        if (identical(_dropdownRoute, route)) _dropdownRoute = null;
      }),
    );
  }

  void _dismissDropdownRoute() {
    final route = _dropdownRoute;
    _dropdownRoute = null;
    if (route?.isActive == true) route!.navigator?.removeRoute(route);
  }

  Widget _dropdown<T>({
    required Key key,
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        key: key,
        value: value,
        isExpanded: true,
        items: items,
        onTap: _trackDropdownRoute,
        onChanged: onChanged,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final authorized = widget.currentOwner();
    final visibleCount = _rows
        .where((job) => _allowedIds.contains(job.id))
        .length;
    final counts = {
      for (final state in DownloadState.values)
        state: _authorizedJobs.where((job) => job.state == state).length,
    };
    final sort = _dropdown<_DownloadSort>(
      key: const ValueKey('downloadSort'),
      label: '排序',
      value: _sort,
      items: const [
        DropdownMenuItem(value: _DownloadSort.original, child: Text('原顺序')),
        DropdownMenuItem(value: _DownloadSort.activity, child: Text('最近活动')),
      ],
      onChanged: (value) {
        if (value == null) return;
        setState(() {
          _sort = value;
          _synchronize(captureActivity: true);
        });
      },
    );
    final noJobs =
        _authorizedJobs.isEmpty &&
        (widget.completedOnly || _arrivalIds.isEmpty);
    final emptyMessage = noJobs
        ? widget.completedOnly
              ? '暂无可播放的已下载剧集'
              : '还没有下载任务'
        : '没有匹配的下载任务';
    return AlertDialog(
      title: Text(widget.completedOnly ? '已下载' : '下载任务'),
      content: !authorized
          ? const SizedBox(width: 520, child: Text('用户或下载权限已变更，请重新打开'))
          : SizedBox(
              width: 620,
              height: (MediaQuery.sizeOf(context).height * .55)
                  .clamp(180, 440)
                  .toDouble(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('downloadQuery'),
                    controller: _query,
                    focusNode: _queryFocus,
                    autofocus: !widget.completedOnly && !_initialEmpty,
                    decoration: InputDecoration(
                      labelText: '搜索标题或分集',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: '清空搜索',
                        icon: const Icon(Icons.clear),
                        onPressed: _query.text.isEmpty
                            ? null
                            : () {
                                _query.clear();
                                _queryFocus.requestFocus();
                              },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (!widget.completedOnly) ...[
                        Expanded(
                          // A dropdown route copies its menu items when opened.
                          // Dispose it when authorization changes so stale
                          // counts cannot outlive the permitted job set.
                          child: KeyedSubtree(
                            key: ValueKey(_authorizationRevision),
                            child: _dropdown<String>(
                              key: const ValueKey('downloadStateFilter'),
                              label: '状态筛选',
                              value: _filter?.name ?? 'all',
                              items: [
                                DropdownMenuItem(
                                  value: 'all',
                                  child: Text('全部（${_authorizedJobs.length}）'),
                                ),
                                for (final state in DownloadState.values)
                                  DropdownMenuItem(
                                    value: state.name,
                                    child: Text(
                                      '${_downloadStateLabel(state)}（${counts[state]}）',
                                    ),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value == null) return;
                                setState(() {
                                  _filter = value == 'all'
                                      ? null
                                      : DownloadState.values.firstWhere(
                                          (state) => state.name == value,
                                        );
                                  _synchronize();
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(child: sort),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$visibleCount 项匹配',
                    key: const ValueKey('downloadMatchCount'),
                  ),
                  if (_rows.isNotEmpty && visibleCount == 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(emptyMessage),
                    ),
                  Expanded(
                    child: _rows.isEmpty
                        ? Center(child: Text(emptyMessage))
                        : ListView.builder(
                            key: const ValueKey('downloadResults'),
                            controller: _scroll,
                            itemExtent: _rowExtent,
                            itemCount: _rows.length,
                            findChildIndexCallback: (key) {
                              final id = (key as ValueKey<String>).value;
                              final index = _rows.indexWhere(
                                (job) => job.id == id,
                              );
                              return index < 0 ? null : index;
                            },
                            itemBuilder: (context, index) {
                              final job = _rows[index];
                              return KeyedSubtree(
                                key: ValueKey(job.id),
                                child: widget.lounge._downloadRow(
                                  context,
                                  widget.store,
                                  job,
                                  completedOnly: widget.completedOnly,
                                  autofocus:
                                      widget.completedOnly &&
                                      job.id == _initialFocusId,
                                  focus: _rowFocus[job.id]!,
                                  currentOwner: widget.currentOwner,
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
      actions: [
        TextButton(
          autofocus: _initialEmpty,
          focusNode: _closeFocus,
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _changes.removeListener(_refresh);
    _query.removeListener(_refresh);
    _query.dispose();
    _queryFocus.dispose();
    _closeFocus.dispose();
    _scroll.dispose();
    for (final focus in _rowFocus.values) {
      focus.dispose();
    }
    super.dispose();
  }
}

extension _LoungeDownloads on _LoungeState {
  bool _canUseDownload(String source) =>
      mounted &&
      !_switchingProfile &&
      _exitRequest == null &&
      profiles?.isLoaded == true &&
      profiles?.canDownload == true &&
      (source.isEmpty ? profiles!.canManageUsers : canAccessSource(source));

  String _sourceFor(DownloadJob job) {
    if (job.sourceId.isNotEmpty) return job.sourceId;
    // Version 1 rows created before download metadata was introduced.
    if (job.episodeId.startsWith('blender-')) return 'blender';
    if (job.episodeId.startsWith('hg-')) return 'hongguo';
    return '';
  }

  void _downloadNotice(String text) {
    if (mounted && !_switchingProfile) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> downloadsDialog({bool completedOnly = false}) async {
    final store = downloads;
    if (store == null) {
      _downloadNotice('临时片库不支持下载任务');
      return;
    }
    final profile = profiles;
    if (profile == null || !profile.isLoaded || !profile.canDownload) {
      _downloadNotice('当前用户没有下载权限');
      return;
    }
    final owner = profile.current?.id;
    bool currentOwner() =>
        mounted &&
        !_switchingProfile &&
        _exitRequest == null &&
        profile.current?.id == owner &&
        profile.canDownload;
    final generation = player.generation;
    List<DownloadJob> completed = const [];
    if (completedOnly) {
      try {
        completed = await store.completedSnapshot();
      } catch (_) {
        if (currentOwner()) _downloadNotice('下载任务读取失败，请检查存储目录');
        return;
      }
      if (!mounted || !currentOwner() || player.generation != generation) {
        return;
      }
    }
    final job = await showDialog<DownloadJob>(
      context: context,
      builder: (context) => _DownloadDialog(
        lounge: this,
        store: store,
        profile: profile,
        completed: completed,
        completedOnly: completedOnly,
        currentOwner: currentOwner,
      ),
    );
    if (job == null || !currentOwner()) return;
    final source = _sourceFor(job);
    bool canPlay() =>
        currentOwner() &&
        _canUseDownload(source) &&
        player.generation == generation;
    if (!canPlay()) return;
    try {
      final file = await store.playableFile(job.id, expected: job);
      if (!canPlay()) return;
      final drama = Drama.downloaded(
        id: job.dramaId.isEmpty ? job.episodeId : job.dramaId,
        title: job.title.isEmpty ? '已下载剧集' : job.title,
        episodeId: job.episodeId,
        episodeTitle: job.episodeTitle.isEmpty
            ? job.episodeId
            : job.episodeTitle,
        sourceId: source,
      );
      await watch(drama, drama.episodes.single, offlineFile: file);
    } on DownloadPlaybackException catch (error) {
      if (canPlay()) _downloadNotice(error.message);
    } on FormatException {
      if (canPlay()) _downloadNotice('剧集信息无效，请删除任务后重新下载');
    }
  }

  Widget _downloadRow(
    BuildContext context,
    DownloadStore store,
    DownloadJob job, {
    required bool completedOnly,
    required bool autofocus,
    required _DownloadRowFocus focus,
    required bool Function() currentOwner,
  }) {
    final allowed = _canUseDownload(_sourceFor(job));
    Widget labelFor(String title) =>
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (completedOnly) {
      if (!allowed || !job.completed) return const SizedBox.shrink();
      final seconds = player.resumeSeconds(job.episodeId);
      return ListTile(
        key: ValueKey('downloaded-${job.id}'),
        autofocus: autofocus,
        focusNode: focus.primary,
        title: labelFor(job.title.isEmpty ? '已下载剧集' : job.title),
        subtitle: Row(
          children: [
            Expanded(
              child: labelFor(
                job.episodeTitle.isEmpty ? job.episodeId : job.episodeTitle,
              ),
            ),
            const SizedBox(width: 12),
            Text(seconds > 0 ? '续播 ${_time(seconds)}' : '离线播放'),
          ],
        ),
        trailing: const Icon(Icons.play_arrow),
        onTap: () => Navigator.pop(context, job),
      );
    }
    final running = job.state == DownloadState.downloading;
    Future<void> change(
      Future<void> Function(String) action, {
      bool needsSource = true,
    }) async {
      if (!currentOwner() ||
          (needsSource && !_canUseDownload(_sourceFor(job)))) {
        return;
      }
      try {
        await action(job.id);
      } catch (_) {
        _downloadNotice('下载操作失败，请检查网络或存储权限');
      }
    }

    return ListTile(
      key: ValueKey('download-${job.id}'),
      title: labelFor(allowed ? _downloadName(job) : '受限下载任务'),
      subtitle: Text(
        allowed
            ? '${_downloadStateLabel(job.state)} · ${job.bytes}/${job.total > 0 ? job.total : "?"} 字节'
            : '当前用户无权访问该来源',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: ValueKey('download-play-${job.id}'),
            focusNode: focus.primary,
            tooltip: !allowed
                ? '受限任务不可播放或下载'
                : job.completed
                ? '播放下载'
                : running
                ? '暂停'
                : '开始或续传',
            icon: Icon(
              !allowed
                  ? Icons.lock_outline
                  : running
                  ? Icons.pause
                  : Icons.play_arrow,
            ),
            onPressed: !allowed
                ? null
                : job.completed
                ? () => Navigator.pop(context, job)
                : () => change(running ? store.pause : store.download),
          ),
          IconButton(
            key: ValueKey('download-delete-${job.id}'),
            focusNode: focus.delete,
            tooltip: '删除下载',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => change(store.remove, needsSource: false),
          ),
        ],
      ),
    );
  }

  Future<void> downloadEpisode(Drama drama, Episode episode) async {
    final store = downloads;
    if (store == null || !_canUseDownload(drama.sourceId)) {
      _downloadNotice('当前用户没有下载权限或片库不可用');
      return;
    }
    try {
      final candidate = chooseMediaCandidate(
        episode.mediaCandidates,
        lineId: player.selectedLineId == 'default'
            ? null
            : player.selectedLineId,
      );
      final url =
          candidate?.url ??
          (drama.sourceId == 'hongguo'
              ? (await widget.hongguo.resolvePlan(episode)).url
              : await widget.source.resolve(episode));
      if (!_canUseDownload(drama.sourceId)) return;
      final root = library.downloadsFile!.parent;
      final path = File.fromUri(root.uri.resolve('downloads/${episode.id}.mp4'))
          .path;
      final job = await store.enqueue(
        id: episode.id,
        episodeId: episode.id,
        url: url,
        filePath: path,
        dramaId: drama.id,
        sourceId: drama.sourceId,
        title: drama.title,
        episodeTitle: episode.title,
      );
      if (!_canUseDownload(drama.sourceId)) return;
      _downloadNotice(job.completed ? '已下载，可在设置的下载任务中播放' : '已加入下载任务');
      if (!job.completed) await store.download(job.id);
    } catch (_) {
      _downloadNotice('下载失败，请检查网络或存储权限');
    }
  }
}
