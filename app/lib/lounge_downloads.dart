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

  Future<void> downloadsDialog() async {
    final store = downloads;
    if (store == null) {
      _downloadNotice('临时片库不支持下载任务');
      return;
    }
    if (profiles?.isLoaded != true || profiles?.canDownload != true) {
      _downloadNotice('当前用户没有下载权限');
      return;
    }
    final generation = player.generation;
    final job = await showDialog<DownloadJob>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('下载任务'),
        content: AnimatedBuilder(
          animation: store,
          builder: (context, _) => SizedBox(
            width: 520,
            child: store.jobs.isEmpty
                ? const Text('还没有下载任务')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final job in store.jobs)
                        _downloadRow(context, store, job),
                    ],
                  ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (job == null || !mounted) return;
    final source = _sourceFor(job);
    if (!_canUseDownload(source)) return;
    try {
      final file = await store.playableFile(job.id);
      if (!_canUseDownload(source) || player.generation != generation) return;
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
      _downloadNotice(error.message);
    } on FormatException {
      _downloadNotice('剧集信息无效，请删除任务后重新下载');
    }
  }

  Widget _downloadRow(
    BuildContext context,
    DownloadStore store,
    DownloadJob job,
  ) {
    final allowed = _canUseDownload(_sourceFor(job));
    final running = job.state == DownloadState.downloading;
    final label = switch (job.state) {
      DownloadState.queued => '等待下载',
      DownloadState.downloading => '下载中',
      DownloadState.paused => '已暂停',
      DownloadState.failed => '下载失败',
      DownloadState.completed => '已完成',
    };
    final title = [
      job.title,
      job.episodeTitle,
    ].where((s) => s.isNotEmpty).join(' · ');
    Future<void> change(Future<void> Function(String) action) async {
      try {
        await action(job.id);
      } catch (_) {
        _downloadNotice('下载操作失败，请检查网络或存储权限');
      }
    }

    return ListTile(
      title: Text(
        title.isEmpty ? job.episodeId : title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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
