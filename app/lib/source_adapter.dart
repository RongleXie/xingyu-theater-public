import 'catalog.dart';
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
  Future<MediaPlan> resolve(Episode episode);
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
  Future<MediaPlan> resolve(Episode episode) async => MediaPlan(
    episodeId: episode.id,
    url: await _source.resolve(episode),
    lineId: 'default',
    quality: 720,
  );
}

/// Deterministic public fixture source used by offline tests and UI previews.
class FixtureSourceAdapter implements SourceAdapter {
  const FixtureSourceAdapter();

  static const _url = 'https://example.test/fixture.mp4';

  @override
  String get id => 'fixture';

  @override
  String get name => 'Public Fixture';

  @override
  SourceCapabilities get capabilities =>
      const SourceCapabilities(lines: true, seasons: true);

  @override
  Future<List<Drama>> list() async => [await detail('fixture-drama')];

  @override
  Future<Drama> detail(String dramaId) async {
    if (dramaId != 'fixture-drama') {
      throw const FormatException('测试站源剧目不存在');
    }
    final candidate = MediaCandidate(
      id: 'fixture-720',
      url: Uri.parse(_url),
      quality: 720,
      lineId: 'main',
    );
    final episode = Episode.online(
      id: 'fixture-1',
      title: '公开样片第1集',
      remoteId: 'fixture-1',
      sourceUrl: Uri.parse('https://example.test/detail/fixture-drama'),
      mediaCandidates: [candidate],
    );
    return Drama.online(
      id: dramaId,
      title: '公开样片',
      summary: '用于离线验收的公开媒体适配器样本。',
      genre: '测试片源',
      pinyin: 'gong kai yang pian',
      sourceId: id,
      playLines: [
        PlayLine(id: 'main', label: '主线路', candidates: [candidate]),
      ],
      seasons: const [DramaSeason(id: '1', label: '第1季')],
      episodes: [episode],
    );
  }

  @override
  Future<MediaPlan> resolve(Episode episode) async {
    final candidate = chooseMediaCandidate(
      episode.mediaCandidates,
      lineId: 'main',
    );
    if (candidate == null) throw const MediaResolutionFailure('测试媒体不可用');
    return MediaPlan(
      episodeId: episode.id,
      url: candidate.url,
      headers: candidate.headers,
      quality: candidate.quality,
      lineId: candidate.lineId,
      subtitleUrls: candidate.subtitleUrls,
    );
  }
}
