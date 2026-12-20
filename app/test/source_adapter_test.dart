import 'package:flutter_test/flutter_test.dart';

import '../lib/source_adapter.dart';

void main() {
  test(
    'fixture source exposes lines, season and a resolvable media plan',
    () async {
      const source = FixtureSourceAdapter();
      final drama = await source.detail('fixture-drama');
      final plan = await source.resolve(drama.episodes.single);
      expect(source.capabilities.lines, isTrue);
      expect(drama.playLines.single.id, 'main');
      expect(drama.seasons.single.label, '第1季');
      expect(plan.quality, 720);
    },
  );
}
