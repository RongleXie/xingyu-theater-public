import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'catalog.dart';
import 'proxy_settings.dart';

abstract interface class OnlineSource {
  Future<List<Drama>> load();
  Future<Uri> resolve(Episode episode);
}

/// PeerTube metadata is queried on demand. Never persist a playback URL.
class BlenderSource implements OnlineSource {
  const BlenderSource({
    this.proxySettings = const ProxySettings(),
    Future<Object?> Function(Uri)? fetch,
  }) : _fetch = fetch;

  final ProxySettings proxySettings;
  final Future<Object?> Function(Uri)? _fetch;
  static const _host = 'video.blender.org';
  static const _channel = 'blender_open_movies';
  static const _maxBytes = 2 * 1024 * 1024;
  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
  static final _preview = RegExp(r'^/lazy-static/thumbnails/[a-f0-9-]+\.jpg$');
  static final _mp4 = RegExp(
    r'^https://video\.blender\.org/object-storage/web_videos/[a-f0-9-]+-([0-9]+)\.mp4$',
  );

  Future<Object?> _fetchJson(Uri uri) =>
      _fetch?.call(uri) ?? _getJson(uri, proxySettings);

  static Future<Object?> _getJson(Uri uri, ProxySettings proxySettings) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    applyProxy(client, proxySettings);
    try {
      return await _read(client, uri).timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }

  static Future<Object?> _read(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('片源响应异常（HTTP ${response.statusCode}）');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > _maxBytes) {
        throw const FormatException('片源响应过大');
      }
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes()));
  }

  // Use the same public, local, CC BY eligibility rule for listing and play.
  static bool _eligible(Map<String, dynamic> video) => switch (video) {
    {
      'licence': {'id': 1},
      'privacy': {'id': 1},
      'channel': {'name': _channel, 'host': _host},
      'isLocal': true,
      'isLive': false,
      'nsfw': false,
    } =>
      true,
    _ => false,
  };

  @override
  Future<List<Drama>> load() async {
    final response = await _fetchJson(
      Uri.https(_host, '/api/v1/video-channels/$_channel/videos', {
        'count': '100',
      }),
    );
    if (response is! Map<String, dynamic> || response['data'] is! List) {
      throw const FormatException('无法读取在线片库');
    }
    final films = <String, ({Episode episode, Uri? poster})>{};
    for (final item in response['data'] as List) {
      // List metadata can omit the state. An explicitly unpublished film
      // must not appear even if its previous listing was public.
      if (item is! Map<String, dynamic> || !_eligible(item)) continue;
      final state = item['state'];
      if (item.containsKey('state') && (state is! Map || state['id'] != 1)) {
        continue;
      }
      final id = item['uuid'],
          name = item['name'],
          preview = item['previewPath'];
      if (id is! String ||
          !_uuid.hasMatch(id) ||
          name is! String ||
          name.trim().isEmpty) {
        continue;
      }
      final title = name.split(RegExp(' [–-] |[.] Official ')).first.trim();
      if (title.isEmpty) continue;
      films[id] = (
        episode: Episode.online(
          id: 'blender-$id',
          title: title,
          originalTitle: name,
          remoteId: id,
          sourceUrl: Uri.https(_host, '/videos/watch/$id'),
          sourceId: 'blender',
        ),
        poster: preview is String && _preview.hasMatch(preview)
            ? Uri.https(_host, preview)
            : null,
      );
    }

    // Editorial order is independent of channel upload order. Future public
    // CC BY films remain discoverable without shipping an updated catalogue.
    final shows = <Drama>[];
    void collect(
      String id,
      String title,
      String pinyin,
      String description,
      List<String> keys,
    ) {
      final entries = keys.map(films.remove).nonNulls.toList();
      if (entries.isEmpty) return;
      shows.add(
        Drama.online(
          id: 'blender-$id',
          title: title,
          genre: '动画短片',
          pinyin: pinyin,
          sourceId: 'blender',
          seasonId: '1',
          summary: description,
          episodes: entries.map((e) => e.episode).toList(),
          posterUrl: entries.map((e) => e.poster).nonNulls.firstOrNull,
        ),
      );
    }

    collect(
      'friends',
      '欢乐搭档',
      'huan le da dang',
      '一颗浆果引发的争夺、宠物的日常与森林里的恶作剧。跟着小动物们，看看平凡的一天能有多少意外。',
      const [
        '23f3ef79-15dc-44c5-aa45-cf92e78a4509', // Caminandes 3
        '7b2eff2a-35f2-4403-9d88-d0dd6e4b5ba1', // The Daily Dweebs
        '6402b77c-b61f-4a06-96ca-c8420a2becf4', // Big Buck Bunny
      ],
    );
    collect(
      'journeys',
      '奇境漫游',
      'qi jing man you',
      '走进四季更迭的山谷与海风吹拂的孤岛，在奇幻世界里遇见意想不到的旅伴。',
      const [
        '3d95fb3d-c866-42c8-9db1-fe82f48ccb95', // Spring
        'f507dfdc-e73e-45a4-9778-d758cbe1ce96', // Cosmos Laundromat
      ],
    );
    collect(
      'art',
      '画中世界',
      'hua zhong shi jie',
      '艺术评论家的争执与手绘英雄的追逐。看看创作者如何用不同的笔触讲故事。',
      const [
        '64222c8a-c4c7-4b3b-9850-7fb2078edcf6', // Glass Half
        '3eb93cab-79a2-4fd5-a636-d42e5c59ddea', // HERO
      ],
    );
    collect(
      'more',
      '开放短片',
      'kai fang duan pian',
      '探索 Blender Open Movies 频道中更多采用署名许可的作品。',
      films.keys.toList(),
    );
    return List.unmodifiable(shows);
  }

  @override
  Future<Uri> resolve(Episode episode) async {
    final id = episode.remoteId;
    if (id == null || !_uuid.hasMatch(id) || episode.id != 'blender-$id') {
      throw const FormatException('无效的在线剧集');
    }
    final video = await _fetchJson(Uri.https(_host, '/api/v1/videos/$id'));
    if (video is! Map<String, dynamic> ||
        video['uuid'] != id ||
        !_eligible(video) ||
        video['state'] is! Map ||
        video['state']['id'] != 1 ||
        video['files'] is! List) {
      throw const FormatException('影片已下架或授权信息不完整');
    }
    Uri? best;
    var height = 0;
    for (final file in video['files'] as List) {
      if (file case {
        'fileUrl': String url,
        'resolution': {'id': int pixels},
        'hasVideo': true,
      }) {
        final match = _mp4.firstMatch(url);
        if (pixels > height && pixels <= 720 && match?.group(1) == '$pixels') {
          best = Uri.parse(url);
          height = pixels;
        }
      }
    }
    return best ?? (throw const FormatException('没有可播放的 MP4 文件'));
  }
}
