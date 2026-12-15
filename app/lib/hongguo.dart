import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'catalog.dart';

/// This order also determines which card wins when multiple lists overlap.
const hongguoRanks = {
  'hot-real-drama': '真人剧热播榜',
  'hot-drama': '综合热播榜',
  'hot-comic-drama': '漫剧热播榜',
  'hot-ai-drama': 'AI 剧热播榜',
  'new-drama': '新剧榜',
  'hot-search-drama': '热搜榜',
  'must-watch-drama': '必看榜',
  'followed-drama': '收藏榜',
};

String? parseHongguoId(String input) {
  final text = input.trim();
  if (HongguoSource._id.hasMatch(text)) return text;
  return HongguoSource._detailUrl.firstMatch(text)?[1];
}

Uri hongguoDetailUri(String id) {
  if (!HongguoSource._id.hasMatch(id)) throw const FormatException('无效的红果剧目');
  return Uri.parse('${HongguoSource._origin}/detail?series_id=$id');
}

class HongguoCard {
  const HongguoCard({required this.id, required this.title, this.posterUrl});
  final String id;
  final String title;
  final Uri? posterUrl;
}

class HongguoRanks {
  HongguoRanks._(this.bySlug, this.cards, this.failed);

  final Map<String, List<HongguoCard>> bySlug;
  final List<HongguoCard> cards;
  final List<String> failed;
}

/// Keep successful (including empty) lists on retry. Merge in display order
/// only after the workers finish so request latency cannot reorder titles.
Future<HongguoRanks> loadHongguoRanks(
  HongguoSource source, {
  HongguoRanks? retry,
}) async {
  final lists = <String, List<HongguoCard>>{...?retry?.bySlug};
  final pending = (retry?.failed ?? hongguoRanks.keys).iterator;
  Future<void> worker() async {
    while (pending.moveNext()) {
      final slug = pending.current;
      try {
        lists[slug] = List.unmodifiable(await source.rank(slug));
      } on Exception {
        // Missing keys are reported separately from successfully empty lists.
      }
    }
  }

  await Future.wait([for (var i = 0; i < 3; i++) worker()]);
  final cards = <String, HongguoCard>{};
  final failed = <String>[];
  for (final slug in hongguoRanks.keys) {
    final list = lists[slug];
    if (list == null) {
      failed.add(slug);
      continue;
    }
    for (final card in list) {
      cards.putIfAbsent(card.id, () => card);
    }
  }
  return HongguoRanks._(
    Map.unmodifiable(lists),
    List.unmodifiable(cards.values),
    List.unmodifiable(failed),
  );
}

/// A verified series page can have metadata without any playable entries.
class HongguoNoEpisodes implements Exception {
  const HongguoNoEpisodes({
    required this.title,
    required this.summary,
    this.posterUrl,
  });
  final String title;
  final String summary;
  final Uri? posterUrl;
}

/// The page identifies the requested episode but does not publish a preview.
class HongguoNoPreview implements Exception {
  const HongguoNoPreview();
}

class HongguoHttpError implements Exception {
  const HongguoHttpError(this.status);
  final int status;

  @override
  String toString() => '红果页面不可用（HTTP $status）';
}

/// Only absence and known upstream failures allow another live candidate.
/// Malformed pages, wrong identities and unexpected errors must stay visible.
bool hongguoUnavailable(Object error) => switch (error) {
  HongguoNoEpisodes() ||
  HongguoNoPreview() ||
  TimeoutException() ||
  SocketException() => true,
  HongguoHttpError(:final status) =>
    const {404, 408, 410, 429}.contains(status) || status >= 500 && status < 600,
  _ => false,
};

typedef _Json = Map<String, dynamic>;

/// Read only structured data published on Hongguo's public pages.
class HongguoSource {
  const HongguoSource({Future<String> Function(Uri)? fetch})
    : _fetch = fetch ?? _get;
  final Future<String> Function(Uri) _fetch;
  static const _origin = 'https://hongguoduanju.com';
  static final _id = RegExp(r'^[1-9][0-9]{0,19}$');
  static final _detailUrl = RegExp(
    r'^https://hongguoduanju\.com/detail\?series_id=([1-9][0-9]{0,19})$',
  );
  static final _link = RegExp(
    r'^https://hongguoduanju\.com/player/([1-9][0-9]{0,19})/(v1_[a-zA-Z0-9_-]{1,128})$',
  );
  static final _script = RegExp(
    r'''<script\b[^>]*\stype\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script\s*>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final _imageHost = RegExp(
    r'^p[0-9]+-(?:novel\.byteimg\.com|reading-sign\.fqnovelpic\.com)$',
  );

  static Uri? poster(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        !_imageHost.hasMatch(uri.host) ||
        !uri.path.startsWith('/novel-pic/')) {
      return null;
    }
    return uri;
  }

  static Future<String> _get(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    Future<String> read() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HongguoHttpError(response.statusCode);
      }
      if (response.headers.contentType?.mimeType != 'text/html') {
        throw const FormatException('红果页面类型不正确');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException('红果页面过大');
        }
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes());
    }

    try {
      return await read().timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }

  static Iterable<_Json> _nodes(String html) sync* {
    for (final tag in _script.allMatches(html)) {
      try {
        final data = jsonDecode(tag[1]!);
        if (data is! _Json) continue;
        final graph = data['@graph'];
        if (graph is List) {
          yield* graph.whereType<_Json>();
        } else {
          yield data;
        }
      } on FormatException {
        continue;
      }
    }
  }

  Future<List<HongguoCard>> rank(String slug) async {
    if (!hongguoRanks.containsKey(slug)) throw const FormatException('无效的红果榜单');
    final address = '$_origin/rank/$slug';
    for (final node in _nodes(await _fetch(Uri.parse(address)))) {
      final entries = node['itemListElement'];
      if (node['@type'] != 'ItemList' ||
          node['url'] != address ||
          entries is! List) {
        continue;
      }
      final seen = <String>{};
      final cards = <HongguoCard>[];
      for (final item in entries) {
        if (item case {
          '@type': 'ListItem',
          'name': String title,
          'url': String url,
        }) {
          final id = _detailUrl.firstMatch(url)?[1];
          if (id == null || title.trim().isEmpty || !seen.add(id)) continue;
          cards.add(
            HongguoCard(
              id: id,
              title: title.trim(),
              posterUrl: poster(item['image']),
            ),
          );
        }
      }
      if (entries.isNotEmpty && cards.isEmpty) break;
      return List.unmodifiable(cards);
    }
    throw const FormatException('无法读取红果榜单');
  }

  Future<Drama> detail(String seriesId) async {
    final address = hongguoDetailUri(seriesId);
    HongguoNoEpisodes? empty;
    for (final node in _nodes(await _fetch(address))) {
      if (node['url'] != address.toString() ||
          !const {'TVSeries', 'TVSeason'}.contains(node['@type'])) {
        continue;
      }
      final title = node['name'], items = node['episode'];
      if (title is! String || title.trim().isEmpty) continue;
      if (node.containsKey('episode') && items is! List) {
        throw const FormatException('红果分集列表结构不正确');
      }
      final total = int.tryParse('${node['numberOfEpisodes']}');
      final entries = <int, Episode>{};
      final seen = <String>{};
      final firstUrl = '$_origin/player/$seriesId';
      var listsFirst = false;
      for (final item in items is List ? items : const []) {
        if (item is _Json &&
            (item['episodeNumber']?.toString() == '1' ||
                item['url'] == firstUrl)) {
          listsFirst = true;
        }
        if (item case {
          '@type': 'TVEpisode',
          'episodeNumber': int n,
          'url': String url,
          'name': String name,
        }) {
          if (n < 1 ||
              (total != null && n > total) ||
              entries.containsKey(n) ||
              name.trim().isEmpty) {
            continue;
          }
          if (n == 1
              ? url != firstUrl
              : _link.firstMatch(url)?[1] != seriesId) {
            continue;
          }
          if (!seen.add(url)) continue;
          entries[n] = Episode.online(
            id: 'hg-$seriesId-$n',
            title: '第$n集',
            remoteId: seriesId,
            originalTitle: name,
            sourceUrl: Uri.parse(url),
          );
        }
      }
      final description = node['description'], genres = node['genre'];
      if (listsFirst && !entries.containsKey(1)) {
        throw const FormatException('红果首集与当前剧目不匹配');
      }
      final posterUrl = poster(node['image']);
      final summary = [
        if (total != null && total > 0) '全剧 $total 集',
        '官网列出 ${entries.length} 集',
        if (description is String && description.trim().isNotEmpty)
          description.trim(),
      ].join(' · ');
      if (entries.isEmpty) {
        if (items is List && items.isNotEmpty) {
          throw const FormatException('红果分集与当前剧目不匹配');
        }
        empty ??= HongguoNoEpisodes(
          title: title.trim(),
          summary: summary,
          posterUrl: posterUrl,
        );
        continue;
      }
      final numbers = entries.keys.toList()..sort();
      final genre = genres is List
          ? genres
                .whereType<String>()
                .where((g) => g.trim().isNotEmpty)
                .firstOrNull
          : null;
      return Drama.online(
        id: 'hg-$seriesId',
        title: title.trim(),
        genre: genre ?? '红果短剧',
        pinyin: 'hong guo',
        posterUrl: posterUrl,
        summary: summary,
        episodes: [for (final number in numbers) entries[number]!],
      );
    }
    throw empty ?? const FormatException('无法读取红果剧目详情');
  }

  Future<Uri> resolve(Episode episode) async {
    final id = episode.remoteId;
    if (id == null ||
        !_id.hasMatch(id) ||
        episode.id != 'hg-$id-1' ||
        episode.sourceUrl?.toString() != '$_origin/player/$id') {
      throw const FormatException('请前往红果官网观看此集');
    }
    var missing = false;
    for (final node in _nodes(await _fetch(episode.sourceUrl!))) {
      if (node case {
        '@type': 'VideoObject',
        'url': String url,
        'name': String name,
        'about': {'@type': 'TVEpisode', '@id': String about},
      }) {
        final match = _link.firstMatch(url);
        if (match == null ||
            match[1] != id ||
            about != '$url#episode' ||
            name != episode.originalTitle ||
            !name.endsWith('第1集')) {
          continue;
        }
        if (!node.containsKey('contentUrl')) {
          missing = true;
          continue;
        }
        final content = node['contentUrl'];
        if (content is String &&
            content == '$_origin/video/public/${match[2]}/360p.mp4') {
          return Uri.parse(content);
        }
        throw const FormatException('红果首集试看地址与分集不匹配');
      }
    }
    if (missing) throw const HongguoNoPreview();
    throw const FormatException('红果首集页面结构或剧目信息不匹配');
  }
}
