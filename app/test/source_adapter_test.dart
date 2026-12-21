import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/hongguo.dart';
import 'package:xingyu/source_adapter.dart';

import 'support/fixture_source_adapter.dart';

void main() {
  test(
    'fixture source exposes lines, season and a resolvable media plan',
    () async {
      const source = FixtureSourceAdapter();
      final drama = await source.detail('fixture-drama');
      final plan = await source.resolve(drama.episodes.single);
      expect(source.capabilities.lines, isTrue);
      expect(drama.playLines.first.id, 'main');
      expect(drama.playLines.length, 2);
      expect(drama.seasons.length, 2);
      expect(
        drama.forSeason(drama.seasons.last).episodes.single.id,
        'fixture-2-1',
      );
      expect(plan.quality, 720);
      final backup = await source.resolve(
        drama.episodes.single,
        lineId: 'backup',
      );
      expect(backup.lineId, 'backup');
      expect(backup.url.toString(), 'https://example.test/fixture-backup.mp4');
      final composite = SourceAdapterResolver(
        adapters: [source],
        hongguo: const HongguoSource(),
      );
      final routed = await composite.resolve(
        drama.episodes.single,
        lineId: 'backup',
      );
      expect(routed.lineId, 'backup');
      expect(routed.url.toString(), 'https://example.test/fixture-backup.mp4');
    },
  );
}
