import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/catalog.dart';

void main() {
  final fixture = File('assets/catalog.json').readAsStringSync();
  final catalog = Catalog.parse(fixture);

  test('fixture links four boards, eight titles and 24 unique episodes', () {
    expect(catalog.items.length, 8);
    expect(catalog.boards.length, 4);
    final episodes = catalog.items.expand((show) => show.episodes);
    expect(episodes.map((e) => e.id).toSet().length, 24);
    expect(catalog.boards.values.first.first, same(catalog.items.first));
    for (final drama in catalog.items) {
      expect(drama.episodes.length, 3);
      expect(drama.episodes.map((e) => e.asset).toSet().length, 3);
      for (final episode in drama.episodes) {
        expect(File(episode.asset).lengthSync(), greaterThan(0));
      }
    }
    expect(catalog.items.clear, throwsUnsupportedError);
    expect(catalog.items.first.episodes.clear, throwsUnsupportedError);
    expect(catalog.boards.values.first.clear, throwsUnsupportedError);
  });

  test(
    'Chinese title, genre, pinyin and initials use stable catalog order',
    () {
      for (final query in [
        '潮汐',
        '海岛悬疑',
        'Chao Xi ',
        'CXLX',
        'chao xi lai xin',
      ]) {
        expect(catalog.search(query).single.id, 'tide');
      }
      expect(catalog.search('mbckwct').single.id, 'train');
      expect(catalog.search('   '), catalog.items);
      expect(catalog.search('不存在'), isEmpty);
    },
  );

  test('invalid catalogs fail without leaking dynamic type errors', () {
    for (final bad in ['[1]', '{}', 'null', '{', '{"items":[],"boards":{}}']) {
      expect(() => Catalog.parse(bad), throwsFormatException);
    }
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (data) => data['items'][0]['episodes'] = [],
      (data) => data['items'][0]['id'] = 'train',
      (data) => data['items'][0]['episodes'][0]['id'] = 'train-2',
      (data) => data['items'][0]['episodes'][0]['asset'] = '../video.mp4',
      (data) => data['items'][0]['summary'] = ' ',
      (data) => data['boards']['榜单'] = ['missing'],
      (data) => data['boards']['榜单'] = ['tide', 'tide'],
      (data) => data['items'][0]['pinyin'] = null,
    ]) {
      final input = jsonDecode(fixture) as Map<String, dynamic>;
      mutate(input);
      expect(() => Catalog.parse(jsonEncode(input)), throwsFormatException);
    }
  });

  group('local library', () {
    late Directory directory;
    late File file;
    late Library library;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('xingyu-test-');
      file = File.fromUri(directory.uri.resolve('library.json'));
      library = Library(file);
    });
    tearDown(() async {
      library.dispose();
      await directory.delete(recursive: true);
    });

    test(
      'remembers preferences and recent distinct searches across restarts',
      () async {
        await Future.wait([
          library.savePreferences(
            const Preferences(
              columns: 4,
              gap: 12,
              backdrop: false,
              autoNext: true,
            ),
          ),
          for (int i = 0; i < 10; i++) library.remember('词$i'),
          library.remember(' 词4 '),
          library.saveProgress('tide-1', 9),
        ]);
        final copy = Library(file);
        addTearDown(copy.dispose);
        await copy.load();
        expect(copy.history.length, 8);
        expect(copy.history.first, '词4');
        expect(copy.history, isNot(contains('词0')));
        expect(copy.preferences.columns, 4);
        expect(copy.preferences.gap, 12);
        expect(copy.preferences.autoNext, isTrue);
        expect(copy.preferences.backdrop, isFalse);
        await copy.clearHistory();
        await library.load();
        expect(library.history, isEmpty);
        expect(library.progress['tide-1'], 9);
      },
    );
    test(
      'serializes overlapping updates and restores a fresh instance',
      () async {
        await library.load();
        await library.toggleFollowing('roof');
        expect(library.favorites, isEmpty);
        await Future.wait([
          library.toggleFavorite('tide'),
          library.toggleReservation('radio'),
          library.saveProgress('tide-1', 17),
          library.toggleFavorite('train'),
          library.toggleFavorite('train'),
          library.saveProgress('tide-1', 5),
          library.saveProgress('train-2', 6),
        ]);
        final resumed = Library(file);
        addTearDown(resumed.dispose);
        await resumed.load();
        expect(resumed.following, {'roof'});
        expect(resumed.favorites, {'tide'});
        expect(resumed.reserved, {'radio'});
        expect(resumed.progress, {'tide-1': 5, 'train-2': 6});
        expect(resumed.favorites.clear, throwsUnsupportedError);
        expect(resumed.progress.clear, throwsUnsupportedError);
        await resumed.toggleReservation('radio');
        expect(resumed.reserved, isEmpty);
        expect(() => resumed.saveProgress('tide-1', -1), throwsRangeError);
      },
    );

    test('different windows merge writes to one library', () async {
      final other = Library(file);
      addTearDown(other.dispose);
      await Future.wait([library.load(), other.load()]);
      await library.toggleFavorite('tide');
      await other.saveProgress('train-1', 8);
      await Future.wait([
        library.toggleReservation('roof'),
        other.remember('潮汐'),
      ]);
      await library.load();
      expect(library.favorites, {'tide'});
      expect(library.reserved, {'roof'});
      expect(library.progress, {'train-1': 8});
      expect(library.history, ['潮汐']);
    });
    test(
      'newer library blocks reading and saving without moving the file',
      () async {
        const raw = '{"version":2,"favorites":["tide"]}';
        await file.writeAsString(raw);
        await expectLater(library.load(), throwsA(isA<NewerLibraryVersion>()));
        await expectLater(
          library.toggleFavorite('radio'),
          throwsA(isA<NewerLibraryVersion>()),
        );
        expect(await file.readAsString(), raw);
      },
    );
    test(
      'migrates an unversioned file without reservations on next save',
      () async {
        await file.writeAsString(
          '{"favorites":["train"],"progress":{"train-2":12}}',
        );
        await library.load();
        expect(library.favorites, {'train'});
        expect(library.progress['train-2'], 12);
        expect(library.reserved, isEmpty);
        await library.toggleReservation('radio');
        expect(jsonDecode(await file.readAsString())['version'], 1);
      },
    );

    test(
      'rejects malformed or unknown schemas before replacing memory',
      () async {
        await library.toggleFavorite('roof');
        for (final bad in [
          '{',
          '{"version":2}',
          '{"favorites":[],"progress":{"tide-2":-3}}',
        ]) {
          await file.writeAsString(bad);
          await expectLater(library.load(), throwsFormatException);
          expect(library.favorites, {'roof'});
          expect(await file.readAsString(), bad);
        }
      },
    );

    test(
      'failed saves keep the previous state and a later retry can succeed',
      () async {
        final blocker = File.fromUri(directory.uri.resolve('library.json.tmp'));
        final temp = await Directory(blocker.path).create();
        await expectLater(
          library.toggleFavorite('roof'),
          throwsA(isA<FileSystemException>()),
        );
        expect(library.favorites, isEmpty);
        await temp.delete();
        await library.toggleFavorite('radio');
        expect(library.favorites, {'radio'});
      },
    );
  });
}
