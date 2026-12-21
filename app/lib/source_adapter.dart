import 'catalog.dart';
import 'hongguo.dart';
import 'media.dart';
import 'online.dart';

class SourceCapabilities {
  const SourceCapabilities({
    this.search = true,
    this.recommends = true,
    this.lines = false,
    this.seasons = false,
  });

  final bool search;
  final bool recommends;
  final bool lines;
  final bool seasons;
}

abstract interface class SourceAdapter {
  String get id;
  String get name;
  SourceCapabilities get capabilities;
  Future<List<Drama>> list();
  Future<Drama> detail(String dramaId);
  Future<MediaPlan> resolve(Episode episode, {String? lineId, int? quality});
}

/// Adapts the existing public Blender source to the P1 source boundary.
class BlenderSourceAdapter implements SourceAdapter {
  BlenderSourceAdapter({BlenderSource source = const BlenderSource()})
    : _source = source;

  final BlenderSource _source;

  @override
  String get id => 'blender';

  @override
  String get name => 'Blender Open Movies';

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<Drama>> list() => _source.load();

  @override
  Future<Drama> detail(String dramaId) async =>
      (await _source.load()).firstWhere((drama) => drama.id == dramaId);

  @override
  Future<MediaPlan> resolve(
    Episode episode, {
    String? lineId,
    int? quality,
  }) async => MediaPlan(
    episodeId: episode.id,
    url: await _source.resolve(episode),
    lineId: 'default',
    quality: 720,
  );
}

class SourceAdapterResolver implements MediaResolver {
  SourceAdapterResolver({
    required Iterable<SourceAdapter> adapters,
    required this.hongguo,
  }) : _adapters = {for (final adapter in adapters) adapter.id: adapter};

  final Map<String, SourceAdapter> _adapters;
  final HongguoSource hongguo;

  SourceAdapter? adapter(String id) => _adapters[id];

  @override
  Future<MediaPlan> resolve(
    EpisodeLike episode, {
    String? lineId,
    int? quality,
  }) async {
    if (episode.sourceId == 'hongguo') {
      if (episode is! Episode) throw const FormatException('红果剧集类型无效');
      final plan = await hongguo.resolvePlan(episode);
      return MediaPlan(
        episodeId: plan.episodeId,
        url: plan.url,
        headers: plan.headers,
        quality: quality ?? plan.quality,
        lineId: lineId ?? plan.lineId,
        subtitleUrls: plan.subtitleUrls,
      );
    }
    final source = _adapters[episode.sourceId];
    if (source == null || episode is! Episode) {
      throw const MediaResolutionFailure('未安装或无权访问该站源', retryable: false);
    }
    return source.resolve(episode, lineId: lineId, quality: quality);
  }
}
