import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/hongguo.dart';

const _base = 'https://hongguoduanju.com';
const _rank = '$_base/rank/hot-real-drama';
const _detail = '$_base/detail?series_id=123';
const _first = '$_base/player/123';
const _page = '$_first/v1_first';
const _content = '$_base/video/public/v1_first/360p.mp4';
String _html(Object data) =>
    '<script data-site="public" type="application/ld+json">${jsonEncode(data)}</script>';

Map<String, Object> _entry(int n, String url) => {
  '@type': 'TVEpisode',
  'episodeNumber': n,
  'name': '示例 第$n集',
  'url': url,
};
Map<String, Object> _series() => {
  '@type': 'TVSeries',
  'url': _detail,
  'name': '示例',
  'genre': ['奇幻'],
  'numberOfEpisodes': '79',
  'episode': [
    _entry(2, '$_first/v1_second'),
    _entry(1, _first),
    _entry(2, '$_first/v1_second'),
    _entry(3, '$_base/player/456/v1_third'),
    _entry(4, '$_first/v1_second'),
    _entry(88, '$_first/v1_end'),
  ],
};
Map<String, Object> _video() => {
  '@type': 'VideoObject',
  'name': '示例 第1集',
  'url': _page,
  'about': {'@type': 'TVEpisode', '@id': '$_page#episode'},
  'contentUrl': _content,
};

void main() {
  test('only accepts a series ID or canonical official detail link', () {
    const id = '7714345386122431512';
    expect(parseHongguoId(' $id '), id);
    expect(parseHongguoId(' $_detail '), '123');
    expect(hongguoDetailUri('123').toString(), _detail);
    expect(parseHongguoId(hongguoDetailUri(id).toString()), id);
    for (final bad in [
      '',
      '0',
      '001',
      '-1',
      '123456789012345678901',
      '12 3',
      'http://hongguoduanju.com/detail?series_id=123',
      'https://hongguoduanju.com.example.org/detail?series_id=123',
      'https://hongguoduanju.com@example.org/detail?series_id=123',
      '$_detail&series_id=456',
      '$_detail#watch',
      _first,
    ]) {
      expect(parseHongguoId(bad), isNull, reason: bad);
      expect(() => hongguoDetailUri(bad), throwsFormatException);
    }
  });

  test(
    'eight ranks merge in order and only missing lists are retried',
    () async {
      final slugs = hongguoRanks.keys.toList();
      expect(slugs, hasLength(8));
      final calls = <String>[];
      final first = Completer<void>();
      var active = 0, maxActive = 0;
      final source = HongguoSource(
        fetch: (uri) async {
          final slug = uri.pathSegments.last;
          final index = slugs.indexOf(slug);
          calls.add(slug);
          active++;
          if (active > maxActive) maxActive = active;
          if (index == 0) await first.future;
          await Future<void>.delayed(Duration.zero);
          if (index == 7) first.complete();
          active--;
          if (index == 1 && calls.length <= 8) throw TimeoutException('late');
          return _html({
            '@type': 'ItemList',
            'url': uri.toString(),
            'itemListElement': [
              if (index != 3) ...[
                {'@type': 'ListItem', 'url': _detail, 'name': slug},
                {'@type': 'ListItem', 'url': '$_detail$index', 'name': '同名'},
              ],
            ],
          });
        },
      );
      final result = await loadHongguoRanks(source);
      expect(maxActive, 3);
      expect(calls, slugs);
      expect(result.failed, [slugs[1]]);
      expect(result.bySlug[slugs[3]], isEmpty);
      expect(result.cards.first.title, slugs.first);
      expect(result.cards.map((c) => c.id), [
        '123',
        '1230',
        '1232',
        '1234',
        '1235',
        '1236',
        '1237',
      ]);
      final fixed = await loadHongguoRanks(source, retry: result);
      expect(calls, [...slugs, slugs[1]]);
      expect(fixed.failed, isEmpty);
      expect(fixed.cards.map((c) => c.id), [
        '123',
        '1230',
        '1231',
        '1232',
        '1234',
        '1235',
        '1236',
        '1237',
      ]);
      expect(result.failed, [slugs[1]]);
    },
  );

  test('all ranks failing is distinct from an empty catalogue', () async {
    final result = await loadHongguoRanks(
      HongguoSource(fetch: (_) async => ''),
    );
    expect(result.cards, isEmpty);
    expect(result.failed, hongguoRanks.keys.toList());
  });

  test('verified metadata survives missing or empty episode lists', () async {
    for (final node in [
      _series()..remove('episode'),
      {..._series(), 'episode': []},
    ]) {
      final source = HongguoSource(
        fetch: (_) async => _html({
          ...node,
          'description': '故事梗概',
          'image': 'https://p3-novel.byteimg.com/novel-pic/cover.image',
        }),
      );
      await expectLater(
        source.detail('123'),
        throwsA(
          isA<HongguoNoEpisodes>()
              .having((e) => e.title, 'title', '示例')
              .having((e) => e.summary, 'summary', '全剧 79 集 · 官网列出 0 集 · 故事梗概')
              .having(
                (e) => e.posterUrl?.host,
                'poster',
                'p3-novel.byteimg.com',
              ),
        ),
      );
      await expectLater(
        source.detail('456'),
        throwsA(
          isA<HongguoStructureError>().having(
            (e) => hongguoUnavailable(e),
            'unavailable',
            isFalse,
          ),
        ),
      );
    }
    final later = HongguoSource(
      fetch: (_) async =>
          _html(_series()..remove('episode')) + _html(_series()),
    );
    expect((await later.detail('123')).episodes, hasLength(2));
  });

  test(
    'rank retains order, deduplicates, filters foreign links and images',
    () async {
      final item = {
        '@type': 'ListItem',
        'url': _detail,
        'name': '示例',
        'image': 'https://p3-novel.byteimg.com/novel-pic/cover.image',
      };
      final source = HongguoSource(
        fetch: (uri) async {
          expect(uri.toString(), _rank);
          return _html({
            '@type': 'ItemList',
            'url': _rank,
            'itemListElement': [
              item,
              item,
              {...item, 'url': 'https://example.org/detail?series_id=123'},
              {
                ...item,
                'url': '${_detail}4',
                'image': 'https://example.org/cover.jpg',
              },
            ],
          });
        },
      );
      final cards = await source.rank('hot-real-drama');
      expect(cards.map((c) => c.id), ['123', '1234']);
      expect(cards.first.posterUrl?.host, 'p3-novel.byteimg.com');
      expect(cards.last.posterUrl, isNull);
    },
  );
  test(
    'rejects malformed pages and mismatched detail or rank identity',
    () async {
      final bad = HongguoSource(
        fetch: (_) async => '<script type="application/ld+json">{</script>',
      );
      Matcher hardStructure() => throwsA(
        isA<HongguoStructureError>().having(
          (e) => hongguoUnavailable(e),
          'unavailable',
          isFalse,
        ),
      );
      await expectLater(bad.rank('hot-drama'), hardStructure());
      await expectLater(bad.detail('123'), hardStructure());
      for (final value in [
        'invalid',
        [_entry(1, '$_base/player/456')],
        [_entry(1, '$_base/player/456'), _entry(2, '$_first/v1_second')],
        [
          _entry(1, _first)..remove('episodeNumber'),
          _entry(2, '$_first/v1_second'),
        ],
        [
          {'unexpected': 'entry'},
        ],
      ]) {
        final wrong = HongguoSource(
          fetch: (_) async => _html({..._series(), 'episode': value}),
        );
        await expectLater(wrong.detail('123'), hardStructure());
      }
      final other = HongguoSource(
        fetch: (_) async =>
            _html(_series()) +
            _html({'@type': 'ItemList', 'url': _rank, 'itemListElement': []}),
      );
      await expectLater(other.detail('456'), hardStructure());
      await expectLater(other.rank('hot-drama'), hardStructure());
      expect(await other.rank('hot-real-drama'), isEmpty);
    },
  );
  test(
    'no fetch for invalid identifiers or a cross-origin series page',
    () async {
      final source = HongguoSource(
        fetch: (_) async => fail('unexpected request'),
      );
      await expectLater(source.rank('../'), throwsFormatException);
      await expectLater(source.detail('123&x=1'), throwsFormatException);
      await expectLater(
        source.resolve(
          Episode.online(
            id: 'hg-123-1',
            title: '第1集',
            remoteId: '123',
            sourceUrl: Uri.parse('https://example.org/player/123'),
          ),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'official links stay available when no first episode is listed',
    () async {
      final source = HongguoSource(
        fetch: (_) async => _html({
          ..._series(),
          'episode': [_entry(2, '$_first/v1_second')],
        }),
      );
      final episode = (await source.detail('123')).episodes.single;
      expect(episode.id, 'hg-123-2');
      expect(episode.sourceUrl.toString(), '$_first/v1_second');
      await expectLater(source.resolve(episode), throwsFormatException);
    },
  );
  for (final type in ['TVSeries', 'TVSeason']) {
    test(
      '$type keeps only sorted, published episodes and re-resolves preview',
      () async {
        final calls = <String>[];
        final source = HongguoSource(
          fetch: (uri) async {
            calls.add(uri.toString());
            if (uri.toString() == _detail) {
              return _html({
                '@graph': [
                  {..._series(), '@type': type},
                ],
              });
            }
            expect(uri.toString(), _first);
            return _html(_video());
          },
        );
        final drama = await source.detail('123');
        expect(drama.id, 'hg-123');
        expect(drama.genre, '奇幻');
        expect(drama.summary, contains('全剧 79 集 · 官网列出 2 集'));
        expect(drama.episodes.map((e) => e.id), ['hg-123-1', 'hg-123-2']);
        expect(drama.episodes.last.sourceUrl.toString(), '$_first/v1_second');
        for (var i = 0; i < 2; i++) {
          expect(
            (await source.resolve(drama.episodes.first)).toString(),
            _content,
          );
        }
        await expectLater(
          source.resolve(drama.episodes.last),
          throwsFormatException,
        );
        expect(calls, [_detail, _first, _first]);
      },
    );
  }
  test(
    'a page without structured data is unavailable, not malformed',
    () async {
      const shell =
          '<html><head></head><body></body>'
          '<script>var glb;glb._\$jsvmprt=function(){};</script></html>';
      final source = HongguoSource(fetch: (_) async => shell);
      await expectLater(
        source.rank('hot-drama'),
        throwsA(
          isA<HongguoStructureError>().having(
            (e) => hongguoUnavailable(e),
            'unavailable',
            isTrue,
          ),
        ),
      );
      Object? detailError;
      try {
        await source.detail('123');
      } catch (error) {
        detailError = error;
      }
      expect(detailError, isA<HongguoStructureError>());
      expect(hongguoUnavailable(detailError!), isTrue);
      final first = (await HongguoSource(
        fetch: (_) async => _html(_series()),
      ).detail('123')).episodes.first;
      Object? previewError;
      try {
        await source.resolve(first);
      } catch (error) {
        previewError = error;
      }
      expect(previewError, isA<HongguoStructureError>());
      expect(hongguoUnavailable(previewError!), isTrue);
    },
  );

  test('anti-bot challenge is classified as upstream unavailable', () async {
    const challenge =
        '<html><body></body><script>window.byted_acrawler.init();'
        'window.__ac_signature="x";window.location.reload();</script></html>';
    final source = HongguoSource(fetch: (_) async => challenge);
    await expectLater(source.detail('123'), throwsA(isA<HongguoChallenge>()));
    await expectLater(
      source.rank('hot-drama'),
      throwsA(isA<HongguoChallenge>()),
    );
    expect(hongguoUnavailable(const HongguoChallenge()), isTrue);
  });

  test(
    'network and empty-page failures stay retryable and keep episode context',
    () async {
      expect(hongguoUnavailable(const TimeoutException('slow')), isTrue);
      expect(hongguoUnavailable(const SocketException('offline')), isTrue);
      expect(hongguoUnavailable(const HandshakeException('tls')), isTrue);
      expect(
        hongguoUnavailable(const HttpException('connection reset')),
        isTrue,
      );
      expect(
        hongguoUnavailable(const HttpException('invalid response')),
        isFalse,
      );

      final first = (await HongguoSource(
        fetch: (_) async => _html(_series()),
      ).detail('123')).episodes.first;
      final source = HongguoSource(fetch: (_) async => '');
      await expectLater(
        source.resolve(first),
        throwsA(isA<HongguoStructureError>()),
      );
      expect(first.id, 'hg-123-1');
      expect(first.remoteId, '123');
      expect(first.sourceUrl.toString(), _first);
    },
  );

  test('never infer a media URL or accept a different identity', () async {
    final first = (await HongguoSource(
      fetch: (_) async => _html(_series()),
    ).detail('123')).episodes.first;
    final missing = HongguoSource(
      fetch: (_) async => _html(_video()..remove('contentUrl')),
    );
    await expectLater(missing.resolve(first), throwsA(isA<HongguoNoPreview>()));
    for (final bad in [
      <String, Object>{},
      {..._video(), 'contentUrl': false},
      {..._video(), 'name': '其他剧 第1集'}..remove('contentUrl'),
      {..._video(), 'name': '示例 第2集'},
      {..._video(), 'url': '$_base/player/456/v1_first'},
      {
        ..._video(),
        'about': {'@type': 'TVEpisode', '@id': '$_first#episode'},
      },
      {..._video(), 'contentUrl': '$_base/video/public/v1_other/360p.mp4'},
      {
        ..._video(),
        'contentUrl': 'https://example.org/video/public/v1_first/360p.mp4',
      },
      {..._video(), 'contentUrl': '$_content?variant=1'},
    ]) {
      final source = HongguoSource(fetch: (_) async => _html(bad));
      await expectLater(
        source.resolve(first),
        throwsA(isA<HongguoStructureError>()),
      );
    }
  });

  test('verified public preview exposes the shared media plan', () async {
    final first = (await HongguoSource(
      fetch: (_) async => _html(_series()),
    ).detail('123')).episodes.first;
    final plan = await HongguoSource(fetch: (_) async => _html(_video()))
        .resolvePlan(first);
    expect(plan.episodeId, first.id);
    expect(plan.lineId, 'preview-360p');
    expect(plan.quality, 360);
    expect(plan.url.toString(), _content);
  });
}
