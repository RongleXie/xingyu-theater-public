import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/online.dart';

const _first = '23f3ef79-15dc-44c5-aa45-cf92e78a4509';
const _second = '7b2eff2a-35f2-4403-9d88-d0dd6e4b5ba1';
const _host = 'video.blender.org';
const _base = 'https://$_host/object-storage/web_videos';
const _film = {
  'isLocal': true,
  'isLive': false,
  'nsfw': false,
  'channel': {'name': 'blender_open_movies', 'host': _host},
  'licence': {'id': 1},
  'privacy': {'id': 1},
  'name': 'Caminandes 3: Llamigos - Funny 3D Animated Short',
  'uuid': _first,
  'previewPath': '/lazy-static/thumbnails/$_first.jpg',
};
final _other = {..._film, 'name': 'The Daily Dweebs', 'uuid': _second};
const _denied = [
  {
    'licence': {'id': null},
  },
  {
    'licence': {'id': 2},
  },
  {
    'licence': {'id': '1'},
  },
  {
    'privacy': {'id': 2},
  },
  {'isLocal': false},
  {
    'state': {'id': 2},
  },
  {'state': null},
  {'isLive': true},
  {'nsfw': true},
  {
    'channel': {'name': 'different', 'host': _host},
  },
  {
    'channel': {'name': 'blender_open_movies', 'host': 'elsewhere.example'},
  },
];

Map<String, Object> _file(int height, {String? url}) => {
  'hasVideo': true,
  'resolution': {'id': height},
  'fileUrl': url ?? '$_base/$_first-$height.mp4',
};

void main() {
  final local = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  final episode = Episode.online(
    id: 'blender-$_first',
    remoteId: _first,
    title: 'Caminandes 3',
  );
  final detail = {
    ..._film,
    'state': {'id': 1},
    'files': [_file(720)],
  };
  test('official catalogue keeps episode identity, attribution and search on refresh', () async {
    final source = BlenderSource(
      fetch: (uri) async {
        expect(
          uri.toString(),
          'https://$_host/api/v1/video-channels/blender_open_movies/videos?count=100',
        );
        return {
          'data': [_other, _film, _film],
        };
      },
    );
    final items = await source.load();
    final show = items.single;
    expect(
      show.posterUrl.toString(),
      'https://$_host/lazy-static/thumbnails/$_first.jpg',
    );
    expect(show.episodes.map((e) => e.remoteId), [_first, _second]);
    final first = show.episodes.first;
    expect(first.originalTitle, _film['name']);
    expect(first.sourceUrl.toString(), 'https://$_host/videos/watch/$_first');
    expect(first.id, episode.id);
    final mixed = local.mergeOnline(items).mergeOnline(items);
    expect(mixed.items.length, local.items.length + 1);
    expect(mixed.boards, local.boards);
    expect(mixed.mergeOnline([]).items, local.items);
    for (final q in [
      '欢乐搭档',
      'hldd',
      'Caminandes',
      'daily dweebs',
      'LLAMIGOS',
      '3D Animated Short',
    ]) {
      expect(mixed.search(q).single, same(show));
    }
    expect(() => local.mergeOnline([show, show]), throwsFormatException);
    expect(() => local.mergeOnline([local.items.first]), throwsFormatException);
    expect(show.episodes.clear, throwsUnsupportedError);
  });
  test(
    'unlicensed, non-public or unrelated rows cannot appear or play',
    () async {
      for (final patch in _denied) {
        final source = BlenderSource(
          fetch: (uri) async => uri.hasQuery
              ? {
                  'data': [
                    {..._film, ...patch},
                  ],
                }
              : {...detail, ...patch},
        );
        expect(await source.load(), isEmpty);
        await expectLater(source.resolve(episode), throwsFormatException);
      }
    },
  );
  test(
    'an unusable cover does not block valid films and malformed responses fail',
    () async {
      final source = BlenderSource(
        fetch: (_) async => {
          'data': [
            null,
            {'uuid': _first},
            {..._other, 'uuid': '/unexpected'},
            {..._film, 'previewPath': '//elsewhere.example/cover.jpg'},
          ],
        },
      );
      expect((await source.load()).single.posterUrl, isNull);
      await expectLater(
        BlenderSource(fetch: (_) async => {'data': null}).load(),
        throwsFormatException,
      );
      await expectLater(
        BlenderSource(
          fetch: (_) async => throw const SocketException('offline'),
        ).load(),
        throwsA(isA<SocketException>()),
      );
    },
  );
  test('resolves every time, selects highest eligible direct file and ignores audio-only files', () async {
    var requests = 0;
    final source = BlenderSource(
      fetch: (uri) async {
        expect(uri.toString(), 'https://$_host/api/v1/videos/$_first');
        requests++;
        return {
          ...detail,
          'files': [
            _file(1080),
            _file(240),
            {..._file(720), 'hasVideo': false},
            _file(536, url: '$_base/$_second-536.mp4'),
            if (requests == 2) _file(720),
            _file(360),
          ],
        };
      },
    );
    expect(
      (await source.resolve(episode)).toString(),
      '$_base/$_second-536.mp4',
    );
    expect(
      (await source.resolve(episode)).toString(),
      '$_base/$_first-720.mp4',
    );
    await expectLater(
      source.resolve(local.items.first.episodes.first),
      throwsFormatException,
    );
    expect(requests, 2);
  });
  test('rejects mismatched or unpublished detail, unsupported or off-origin files', () async {
    for (final change in [
      {'uuid': _second},
      {
        'state': {'id': 2},
      },
      {'files': null},
      {
        'files': [
          _file(1080),
          _file(0),
          _file(720, url: '$_base/$_first-1080.mp4'),
          _file(
            360,
            url:
                'https://elsewhere.example/object-storage/web_videos/$_first-360.mp4',
          ),
          _file(
            360,
            url: 'http://$_host/object-storage/web_videos/$_first-360.mp4',
          ),
          _file(360, url: '$_base/../$_first-360.mp4'),
          _file(360, url: '$_base/$_first-360.webm'),
        ],
      },
    ]) {
      final source = BlenderSource(fetch: (_) async => {...detail, ...change});
      await expectLater(source.resolve(episode), throwsFormatException);
    }
  });
}
