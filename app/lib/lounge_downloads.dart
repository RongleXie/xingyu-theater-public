part of 'main.dart';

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
      builder: (context) => AnimatedBuilder(
        animation: Listenable.merge([
          if (!completedOnly) store,
          profile,
          player.progressChanges,
        ]),
        builder: (context, _) {
          final authorized = currentOwner();
          final jobs = !authorized
              ? const <DownloadJob>[]
              : completedOnly
              ? completed
                    .where((job) => _canUseDownload(_sourceFor(job)))
                    .toList()
              : store.jobs;
          return AlertDialog(
            title: Text(completedOnly ? '已下载' : '下载任务'),
            content: SizedBox(
              width: 520,
              child: jobs.isEmpty
                  ? Text(
                      !authorized
                          ? '用户或下载权限已变更，请重新打开'
                          : completedOnly
                          ? '暂无可播放的已下载剧集'
                          : '还没有下载任务',
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: jobs.length,
                      itemBuilder: (context, index) => _downloadRow(
                        context,
                        store,
                        jobs[index],
                        completedOnly: completedOnly,
                        autofocus: completedOnly && index == 0,
                      ),
                    ),
            ),
            actions: [
              TextButton(
                autofocus: jobs.isEmpty,
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            ],
          );
        },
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
    final name = [
      job.title,
      job.episodeTitle,
    ].where((s) => s.isNotEmpty).join(' · ');
    final running = job.state == DownloadState.downloading;
    final label = switch (job.state) {
      DownloadState.queued => '等待下载',
      DownloadState.downloading => '下载中',
      DownloadState.paused => '已暂停',
      DownloadState.failed => '下载失败',
      DownloadState.completed => '已完成',
    };
    Future<void> change(Future<void> Function(String) action) async {
      try {
        await action(job.id);
      } catch (_) {
        _downloadNotice('下载操作失败，请检查网络或存储权限');
      }
    }

    return ListTile(
      title: labelFor(
        !allowed
            ? '受限下载任务'
            : name.isEmpty
            ? job.episodeId
            : name,
      ),
      subtitle: Text(
        allowed
            ? '$label · ${job.bytes}/${job.total > 0 ? job.total : "?"} 字节'
            : '当前用户无权访问该来源',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: job.completed
                ? '播放下载'
                : running
                ? '暂停'
                : '开始或续传',
            icon: Icon(running ? Icons.pause : Icons.play_arrow),
            onPressed: !allowed
                ? null
                : job.completed
                ? () => Navigator.pop(context, job)
                : () => change(running ? store.pause : store.download),
          ),
          IconButton(
            tooltip: '删除下载',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => change(store.remove),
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
