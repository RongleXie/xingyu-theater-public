part of 'main.dart';

extension _LoungeRemote on _LoungeState {
  bool get connected => remote.paired || remote.acceptingPair;
  Map<String, dynamic> snapshot() => {
    'generation': player.generation,
    'episode': player.episode?.id,
    'offline': player.isOfflineFile,
    'playing': player.playing,
    'phase': player.phase,
    'speedPending': player.speedPending,
    'speedNotice': player.speedNotice,
    'speed': player.speed,
    'saveError': player.saveError,
    'temporaryNotice': player.temporaryNotice,
    'error': player.error,
    'position': player.position,
    'duration': player.duration,
    'preloading': player.preloading,
    'preloadingEpisode': player.preloadingEpisodeId,
    'selectedLine': player.selectedLineId,
    'lineError': player.lineError,
    'canRetry': player.error != null,
    'canRetrySave': player.canRetrySave,
    'canCancelSpeed': player.canCancelSpeed,
    'boards': {
      for (final entry in catalog.boards.entries)
        entry.key: entry.value.map((d) => d.id).toList(),
    },
    'items': [
      if (offlineDrama case final d? when _canUseDownload(d.sourceId))
        {
          'id': d.id,
          'title': d.title,
          'summary': '离线播放',
          'genre': d.genre,
          'pinyin': d.pinyin,
          'favorite': false,
          'reserved': false,
          'episodes': [
            {'id': d.episodes.first.id, 'title': d.episodes.first.title},
          ],
        },
      if (preview case final d? when canAccessSource('hongguo'))
        {
          'id': d.id,
          'title': d.title,
          'summary': '红果官网公开试看',
          'genre': d.genre,
          'pinyin': d.pinyin,
          'favorite': false,
          'reserved': false,
          'episodes': [
            {'id': d.episodes.first.id, 'title': '首集试看'},
          ],
        },
      for (final d in catalog.items)
        if (d.id != offlineDrama?.id &&
            (!d.isOnline || canAccessSource(d.sourceId)))
          {
            'id': d.id,
            'title': d.title,
            'summary': d.summary,
            'genre': d.genre,
            'pinyin': d.pinyin,
            'favorite': library.favorites.contains(d.id),
            'reserved': library.reserved.contains(d.id),
            'episodes': [
              for (final e in d.episodes) {'id': e.id, 'title': e.title},
            ],
          },
    ],
  };
  Future<void> command(String action, String? id, int generation) async {
    if (!mounted ||
        _switchingProfile ||
        _exitRequest != null ||
        generation != player.generation) {
      return;
    }
    switch (action) {
      case 'select':
        if (offlineDrama?.episodes.first.id == id && offlineDrama != null) {
          if (_canUseDownload(offlineDrama!.sourceId)) await player.play();
          return;
        }
        final current = preview;
        if (current != null && current.episodes.first.id == id) {
          if (!canAccessSource('hongguo')) return;
          await watch(current, current.episodes.first, isPreview: true);
          return;
        }
        final d = catalog.items
            .where(
              (d) =>
                  d.episodes.any((e) => e.id == id) &&
                  (!d.isOnline || canAccessSource(d.sourceId)),
            )
            .firstOrNull;
        if (d == null) return;
        await watch(d, d.episodes.firstWhere((e) => e.id == id));
      case 'next':
        await player.next();
      case 'play':
        await player.play();
      case 'retry':
        if (player.error == null) return;
        await player.play();
      case 'pause':
        await player.pause();
      case 'cancelSpeed':
        player.cancelSpeedChange();
      case 'seek':
        final seconds = int.tryParse(id ?? '');
        if (seconds == null) return;
        await player.seek(seconds);
      case 'speed':
        final value = double.tryParse(id ?? '');
        if (value == null) return;
        await player.changeSpeed(value);
    }
  }

  Future<void> disconnect() async {
    tick?.cancel();
    await remote.stop();
    if (mounted) refresh(() => pairingError = null);
  }

  Future<void> pairing() async {
    if (!showRemote) remoteFocus = FocusManager.instance.primaryFocus;
    refresh(() {
      showRemote = true;
      interfaces = null;
      pairingError = null;
    });
    try {
      final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
      if (mounted) {
        refresh(
          () => interfaces = list
              .expand((i) => i.addresses)
              .where((a) => !a.isLoopback && RemoteServer.isLocal(a))
              .toList(),
        );
      }
    } on SocketException {
      if (mounted) refresh(() => pairingError = '无法读取本机网络');
    }
  }

  Future<void> bind(InternetAddress address) async {
    try {
      await remote.stop();
      if (!mounted) return;
      await remote.start(address);
      if (!mounted) {
        await remote.stop();
        return;
      }
      tick?.cancel();
      tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (!connected) {
          t.cancel();
          unawaited(remote.stop());
          pairingError = '配对已结束，请重新开启';
        }
        if (showRemote || !connected) refresh(() {});
      });
      refresh(() => pairingError = null);
    } on SocketException {
      if (mounted) refresh(() => pairingError = '当前网络不可用，请更换网络');
    }
  }
}
