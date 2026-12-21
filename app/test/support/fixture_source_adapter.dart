import 'package:xingyu/catalog.dart';
import 'package:xingyu/media.dart';
import 'package:xingyu/source_adapter.dart';

/// Deterministic second-source fixture for offline contract tests.
class FixtureSourceAdapter implements SourceAdapter {
  const FixtureSourceAdapter();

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
    final main = MediaCandidate(
      id: 'fixture-720',
      url: Uri.parse('https://example.test/fixture.mp4'),
      quality: 720,
      lineId: 'main',
    );
    final backup = MediaCandidate(
      id: 'fixture-backup-720',
      url: Uri.parse('https://example.test/fixture-backup.mp4'),
      quality: 720,
      lineId: 'backup',
    );
    final first = Episode.online(
      id: 'fixture-1',
      title: '公开样片第1集',
      remoteId: 'fixture-1',
      sourceId: id,
      mediaCandidates: [main, backup],
    );
    final secondSeasonEpisode = Episode.online(
      id: 'fixture-2-1',
      title: '公开样片第二季第1集',
      remoteId: 'fixture-2-1',
      sourceId: id,
      mediaCandidates: [
        MediaCandidate(
          id: 'fixture-2-720',
          url: Uri.parse('https://example.test/fixture-season-2.mp4'),
          quality: 720,
          lineId: 'main',
        ),
      ],
    );
    return Drama.online(
      id: dramaId,
      title: '公开样片',
      summary: '用于离线验收的公开媒体适配器样本。',
      genre: '测试片源',
      pinyin: 'gong kai yang pian',
      sourceId: id,
      playLines: [
        PlayLine(id: 'main', label: '主线路', candidates: [main]),
        PlayLine(id: 'backup', label: '备用线路', candidates: [backup]),
      ],
      seasons: [
        DramaSeason(id: '1', label: '第1季', episodes: [first]),
        DramaSeason(id: '2', label: '第2季', episodes: [secondSeasonEpisode]),
      ],
      episodes: [first],
    );
  }

  @override
  Future<MediaPlan> resolve(
    Episode episode, {
    String? lineId,
    int? quality,
  }) async {
    final candidate = chooseMediaCandidate(
      episode.mediaCandidates,
      lineId: lineId,
      quality: quality,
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
