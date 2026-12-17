import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';
import 'package:xingyu/playback.dart';

import 'support/test_decoder.dart';

const _samples = [
  (id: '7717682679008742424', type: 'TVSeason', title: '公路求生榜一第四季', total: 191),
  (id: '7714345386122431512', type: 'TVSeries', title: '与君朝朝赴明月', total: 79),
];

Map<String, dynamic> _fixture(String kind, String id) =>
    jsonDecode(File('test/fixtures/hongguo/$kind-$id.json').readAsStringSync())
        as Map<String, dynamic>;

String _html(Map<String, dynamic> node) =>
    '<script type="application/ld+json">${jsonEncode(node)}</script>';

HongguoSource _source(
  Map<String, dynamic> detail,
  Map<String, dynamic> preview, {
  List<Uri>? requests,
}) => HongguoSource(
  fetch: (uri) async {
    requests?.add(uri);
    if (uri.toString() == detail['url']) return _html(detail);
    final first = (detail['episode'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((item) => item['episodeNumber'] == 1);
    expect(uri.toString(), first['url']);
    return _html(preview);
  },
);

Matcher get _identityFailure => isA<HongguoStructureError>().having(
  hongguoUnavailable,
  'upstream unavailable',
  isFalse,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final sample in _samples) {
    test(
      'captured ${sample.type} lists explicit episodes and rechecks preview publication',
      () async {
        final detail = _fixture('detail', sample.id);
        final preview = _fixture('preview', sample.id);
        expect(detail['@type'], sample.type);
        expect(detail['numberOfEpisodes'], sample.total);
        // Exercise ordering using the published entries, keeping their IDs.
        detail['episode'] = (detail['episode'] as List).reversed.toList();
        final requests = <Uri>[];
        final source = _source(detail, preview, requests: requests);
        final drama = await source.detail(sample.id);

        expect(drama.id, 'hg-${sample.id}');
        expect(drama.title, sample.title);
        expect(drama.summary, contains('全剧 ${sample.total} 集 · 官网列出 3 集'));
        expect(drama.episodes.map((episode) => episode.id), [
          for (var n = 1; n <= 3; n++) 'hg-${sample.id}-$n',
        ]);
        final first = drama.episodes.first;
        expect(first.remoteId, sample.id);
        expect(first.originalTitle, '${sample.title} 第1集');
        expect(
          first.sourceUrl.toString(),
          'https://hongguoduanju.com/player/${sample.id}',
        );
        expect((await source.resolve(first)).toString(), preview['contentUrl']);

        // A second selection must observe a withdrawn public media field.
        preview.remove('contentUrl');
        await expectLater(
          source.resolve(first),
          throwsA(isA<HongguoNoPreview>()),
        );
        await expectLater(
          source.resolve(drama.episodes[1]),
          throwsFormatException,
        );
        expect(requests, [
          hongguoDetailUri(sample.id),
          first.sourceUrl,
          first.sourceUrl,
        ]);
      },
    );

    test('captured ${sample.type} rejects a foreign first episode', () async {
      final detail = _fixture('detail', sample.id);
      final other = _samples.firstWhere((item) => item.id != sample.id);
      final foreign = _fixture('detail', other.id);
      (detail['episode'] as List)[0] = (foreign['episode'] as List).first;
      final source = _source(detail, _fixture('preview', sample.id));
      await expectLater(source.detail(sample.id), throwsA(_identityFailure));
    });

    test(
      'captured ${sample.type} refuses cross-series metadata and media',
      () async {
        final other = _samples.firstWhere((item) => item.id != sample.id);
        final foreignDetail = HongguoSource(
          fetch: (_) async => _html(_fixture('detail', other.id)),
        );
        await expectLater(
          foreignDetail.detail(sample.id),
          throwsA(_identityFailure),
        );

        final mismatches = [
          _fixture('preview', other.id),
          _fixture('preview', sample.id)..['name'] = '${other.title} 第1集',
          _fixture('preview', sample.id)
            ..['contentUrl'] = _fixture('preview', other.id)['contentUrl'],
        ];
        for (final preview in mismatches) {
          final source = _source(_fixture('detail', sample.id), preview);
          final first = (await source.detail(sample.id)).episodes.first;
          await expectLater(source.resolve(first), throwsA(_identityFailure));
        }
      },
    );
  }

  test('a challenge after captured detail blocks preview resolution', () async {
    final sample = _samples.first;
    final valid = _source(
      _fixture('detail', sample.id),
      _fixture('preview', sample.id),
    );
    final first = (await valid.detail(sample.id)).episodes.first;
    final challenge = File('test/fixtures/hongguo/challenge.html')
        .readAsStringSync();
    final requests = <Uri>[];
    final source = HongguoSource(
      fetch: (uri) async {
        requests.add(uri);
        return challenge;
      },
    );
    final unavailable = isA<HongguoChallenge>().having(
      hongguoUnavailable,
      'upstream unavailable',
      isTrue,
    );
    await expectLater(source.resolve(first), throwsA(unavailable));
    await expectLater(source.detail(sample.id), throwsA(unavailable));
    await expectLater(source.rank('hot-drama'), throwsA(unavailable));
    expect(requests, [
      first.sourceUrl,
      hongguoDetailUri(sample.id),
      Uri.parse('https://hongguoduanju.com/rank/hot-drama'),
    ]);
  });

  test(
    'captured preview playback persists only stable episode identity',
    () async {
      final sample = _samples.first;
      final detail = _fixture('detail', sample.id);
      final preview = _fixture('preview', sample.id);
      final source = _source(detail, preview);
      final drama = await source.detail(sample.id);
      final directory = await Directory.systemTemp.createTemp(
        'xingyu-captured-',
      );
      final file = File.fromUri(directory.uri.resolve('library.json'));
      final library = Library(file);
      addTearDown(() async {
        await library.flush();
        library.dispose();
        await directory.delete(recursive: true);
      });
      await library.load();
      final bundled = Catalog.parse(
        File('assets/catalog.json').readAsStringSync(),
      );
      final opened = <Uri>[];
      final player = Playback(
        library,
        bundled.mergeOnline([drama]),
        hongguo: source,
        networkFactory: (uri) {
          opened.add(uri);
          return TestDecoder();
        },
      );
      addTearDown(() async {
        await player.close();
        player.dispose();
      });
      final first = drama.episodes.first;
      await player.select(first);
      expect(player.error, isNull);
      expect(player.playing, isTrue);
      expect(opened.single.toString(), preview['contentUrl']);
      await player.seek(7);
      await player.pause();
      await player.close();
      await library.flush();

      final text = await file.readAsString();
      final snapshot = jsonDecode(text) as Map<String, dynamic>;
      expect(snapshot['progress'], {first.id: 7});
      expect((snapshot['progressSessionOwners'] as Map).keys, [first.id]);
      for (final forbidden in ['http', 'contentUrl', 'sourceUrl', 'v1_']) {
        expect(text, isNot(contains(forbidden)));
      }
      final reopened = Library(file);
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.progress, {first.id: 7});
    },
  );
}
