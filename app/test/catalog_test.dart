import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/catalog.dart';
import 'package:xingyu/proxy_settings.dart';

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

  test(
    'a downloaded episode retains its progress key without a network source',
    () {
      Drama downloaded(String episodeId) => Drama.downloaded(
        id: 'collection',
        title: '动画合集',
        episodeId: episodeId,
        episodeTitle: '短片',
        sourceId: 'blender',
      );
      final show = downloaded('film-1');
      expect(show.isOnline, isFalse);
      expect(show.sourceId, 'blender');
      expect(show.posterUrl, isNull);
      final episode = show.episodes.single;
      expect(episode.id, 'film-1');
      expect(episode.title, '短片');
      expect(episode.sourceId, 'blender');
      expect(episode.asset, isEmpty);
      expect(episode.remoteId, isNull);
      expect(episode.sourceUrl, isNull);
      expect(episode.mediaCandidates, isEmpty);
      expect(() => downloaded('../movie.mp4'), throwsFormatException);
    },
  );

  test('Hongguo browser preferences validate optional persisted values', () {
    final valid = Preferences.read({
      'hongguoRank': 'hot-search-drama',
      'hongguoQuery': '潮汐',
      'hongguoAllRanks': true,
    });
    expect(valid.hongguoRank, 'hot-search-drama');
    expect(valid.hongguoQuery, '潮汐');
    expect(valid.hongguoAllRanks, isTrue);

    final invalid = Preferences.read({
      'hongguoRank': 'invalid-rank',
      'hongguoQuery': '词' * 101,
      'hongguoAllRanks': true,
    });
    expect(invalid.hongguoRank, isEmpty);
    expect(invalid.hongguoQuery, isEmpty);
    expect(invalid.hongguoAllRanks, isTrue);
    expect(Preferences.read(null).hongguoAllRanks, isFalse);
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
            columns: 4,
            gap: 12,
            backdrop: false,
            autoNext: true,
            hongguoRank: 'new-drama',
            hongguoQuery: '潮汐',
            hongguoAllRanks: true,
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
        expect(copy.preferences.hongguoRank, 'new-drama');
        expect(copy.preferences.hongguoQuery, '潮汐');
        expect(copy.preferences.hongguoAllRanks, isTrue);
        await copy.clearHistory();
        await library.load();
        expect(library.history, isEmpty);
        expect(library.progress['tide-1'], 9);
      },
    );

    test('exports and imports a validated library snapshot', () async {
      await library.savePreferences(columns: 4, localOnly: true);
      await library.setFavorite('tide', true);
      await library.remember('潮汐');
      await library.saveProgress('tide-1', 17);

      final exported = await library.exportJson();
      final importedFile = File.fromUri(directory.uri.resolve('imported.json'));
      final imported = Library(importedFile);
      addTearDown(imported.dispose);
      await imported.importJson(exported);
      expect(imported.preferences.columns, 4);
      expect(imported.preferences.localOnly, isTrue);
      expect(imported.favorites, contains('tide'));
      expect(imported.history, contains('潮汐'));
      expect(imported.progress['tide-1'], 17);
    });

    test(
      'persists proxy settings locally and omits them from exports',
      () async {
        const proxy = ProxySettings(
          mode: ProxyMode.manual,
          host: '127.0.0.1',
          port: 8080,
          username: 'proxy-user',
          password: 'proxy-password-secret',
        );
        await library.savePreferences(proxySettings: proxy);

        final restored = Library(file);
        addTearDown(restored.dispose);
        await restored.load();
        expect(restored.preferences.proxySettings.mode, ProxyMode.manual);
        expect(restored.preferences.proxySettings.host, '127.0.0.1');
        expect(restored.preferences.proxySettings.port, 8080);
        expect(restored.preferences.proxySettings.username, 'proxy-user');
        expect(
          restored.preferences.proxySettings.password,
          'proxy-password-secret',
        );

        final exported = await restored.exportJson();
        expect(exported, isNot(contains('proxy-password-secret')));
        expect(exported, isNot(contains('proxy-user')));
        expect(exported, isNot(contains('127.0.0.1')));
        final importedFile = File.fromUri(
          directory.uri.resolve('proxy-import.json'),
        );
        final imported = Library(importedFile);
        addTearDown(imported.dispose);
        await imported.importJson(exported);
        expect(imported.preferences.proxySettings.isDefault, isTrue);
      },
    );

    test('invalid import leaves the existing library unchanged', () async {
      await library.setFavorite('tide', true);
      final original = await file.readAsBytes();
      await expectLater(
        library.importJson('{"version":99}'),
        throwsA(isA<NewerLibraryVersion>()),
      );
      await expectLater(
        library.importJson('{"favorites":[],"progress":{"tide-1":-1}}'),
        throwsFormatException,
      );
      expect(await file.readAsBytes(), original);
      expect(library.favorites, contains('tide'));
    });

    test('restoring an older backup retires every owner without reusing a revision', () async {
      final other = Library(file);
      addTearDown(other.dispose);
      const id = 'tide-1';
      await library.savePreferences(
        columns: 4,
        proxySettings: const ProxySettings(mode: ProxyMode.direct),
      );
      final first = await library.beginProgressSession(id);
      await library.saveProgressForSession(id, 7, first.revision);
      final legacyBackup = await file.readAsString();
      final portable = jsonDecode(await library.exportJson()) as Map;
      expect(portable, isNot(contains('progressSessionSequence')));
      expect(portable, isNot(contains('progressSessionOwners')));
      expect(portable['preferences'], isNot(contains('proxy')));

      final newer = await other.beginProgressSession(id);
      final secondEpisode = await other.beginProgressSession('train-1');
      await other.saveProgressForSession(id, 23, newer.revision);
      await other.savePreferences(
        columns: 8,
        proxySettings: const ProxySettings(
          mode: ProxyMode.manual,
          host: '127.0.0.1',
          port: 8043,
          username: 'local-user',
          password: 'local-only',
        ),
      );

      await library.importJson(legacyBackup);
      final stored = jsonDecode(await file.readAsString());
      expect(stored['progressSessionOwners'], isEmpty);
      expect(stored['progressSessionSequence'], secondEpisode.revision);
      expect(library.progress, {id: 7});
      expect(library.preferences.columns, 4);
      expect(library.preferences.proxySettings.password, 'local-only');
      expect(
        await library.saveProgressForSession(id, 45, first.revision),
        isFalse,
      );
      expect(
        await other.saveProgressForSession(id, 46, newer.revision),
        isFalse,
      );
      expect(
        await other.saveProgressForSession(
          'train-1',
          47,
          secondEpisode.revision,
        ),
        isFalse,
      );

      final reopened = Library(file);
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.preferences.proxySettings.password, 'local-only');
      final next = await reopened.beginProgressSession(id);
      expect(next.revision, greaterThan(secondEpisode.revision));
      expect(next.seconds, 7);
      expect(
        await other.saveProgressForSession(id, 50, newer.revision),
        isFalse,
      );
      expect(
        await reopened.saveProgressForSession(id, 8, next.revision),
        isTrue,
      );
    });

    test('portable imports ignore foreign ownership and proxy fields in all backup versions', () async {
      for (final version in [0, 1, 2]) {
        final owner = await library.beginProgressSession('tide-1');
        await library.importJson(
          jsonEncode({
            if (version != 0) 'version': version,
            'favorites': ['tide'],
            if (version != 0) 'reserved': [],
            'progress': {'tide-1': 13},
            'preferences': {
              'proxy': {
                'mode': 'manual',
                'host': 'foreign.invalid',
                'port': 8043,
              },
            },
            'progressSessionSequence': 0x7fffffffffffffff,
            'progressSessionOwners': {'tide-1': owner.revision},
          }),
        );
        expect(library.preferences.proxySettings.isDefault, isTrue);
        expect(
          await library.saveProgressForSession('tide-1', 14, owner.revision),
          isFalse,
        );
        final next = await library.beginProgressSession('tide-1');
        expect(next.revision, owner.revision + 1);
        expect(next.seconds, 13);
      }
    });

    test('a failed import keeps the active owner and original bytes', () async {
      final owner = await library.beginProgressSession('tide-1');
      final original = await file.readAsBytes();
      final blocker = await Directory('${file.path}.tmp').create();
      await expectLater(
        library.importJson('{"favorites":["train"],"progress":{}}'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await file.readAsBytes(), original);
      expect(library.favorites, isEmpty);
      await blocker.delete();
      expect(
        await library.saveProgressForSession('tide-1', 9, owner.revision),
        isTrue,
      );
    });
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

    test(
      'flush waits for queued updates without reading or writing on its own',
      () async {
        await library.flush();
        expect(await directory.list().isEmpty, isTrue);
        final writes = Future.wait([
          library.remember('潮汐'),
          library.saveProgress('tide-1', 5),
        ]);
        await library.flush();
        expect(library.progress['tide-1'], 5);
        expect(jsonDecode(await file.readAsString())['history'], ['潮汐']);
        await writes;
      },
    );

    test('storage notices show only known labels and the numeric OS code', () {
      final denied = Platform.isWindows ? 5 : 13;
      String describe(int code) => libraryFailureMessage(
        PathAccessException(
          file.path,
          OSError('private OS detail', code),
          'private message',
        ),
      );
      expect(describe(denied), '访问个人片库失败，访问被拒绝（系统错误 $denied）');
      expect(describe(999), '访问个人片库失败（系统错误 999）');
      if (Platform.isWindows) {
        for (final code in [32, 33]) {
          expect(describe(code), '访问个人片库失败，文件被占用（系统错误 $code）');
        }
      }
    });

    test('runtime lock contention expires without late writes and retries short waits', () async {
      await library.saveProgress('tide-1', 2);
      final original = await file.readAsString();
      final handle = await File('${file.path}.lock')
          .open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        final timer = Stopwatch()..start();
        await expectLater(
          library.saveProgress('tide-1', 8).timeout(const Duration(seconds: 7)),
          throwsA(
            isA<FileSystemException>().having(
              libraryFailureMessage,
              'diagnostic',
              contains('获取片库锁失败，文件被占用'),
            ),
          ),
        );
        expect(timer.elapsedMilliseconds, greaterThanOrEqualTo(1900));
        expect(library.progress['tide-1'], 2);
        final released = Future<void>.delayed(
          const Duration(milliseconds: 320),
          () async {
            await handle.unlock();
          },
        );
        await library
            .setFavorite('roof', true)
            .timeout(const Duration(seconds: 7));
        await released;
      } finally {
        await handle.close();
      }
      await library.flush();
      final saved = jsonDecode(await file.readAsString());
      expect(saved['favorites'], ['roof']);
      expect(saved['progress'], jsonDecode(original)['progress']);
    }, skip: !Platform.isWindows);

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

    test('stale windows merge only the settings they changed', () async {
      final other = Library(file);
      final reopened = Library(file);
      addTearDown(other.dispose);
      addTearDown(reopened.dispose);
      await Future.wait([library.load(), other.load()]);
      expect(library.preferences.localOnly, isFalse);
      await library.savePreferences(autoNext: true, localOnly: true);
      expect(other.preferences.autoNext, isFalse);
      expect(other.preferences.localOnly, isFalse);
      await other.savePreferences(columns: 4);
      await reopened.load();
      expect(reopened.preferences.autoNext, isTrue);
      expect(reopened.preferences.localOnly, isTrue);
      expect(reopened.preferences.columns, 4);
      await Future.wait([
        library.savePreferences(gap: 12, columns: 5),
        other.savePreferences(backdrop: false, columns: 8),
      ]);
      await reopened.load();
      expect(reopened.preferences.autoNext, isTrue);
      expect(reopened.preferences.columns, 8);
      expect(reopened.preferences.gap, 12);
      expect(reopened.preferences.backdrop, isFalse);
      expect(reopened.preferences.localOnly, isTrue);
      await library.savePreferences(localOnly: false);
      await reopened.load();
      expect(reopened.preferences.localOnly, isFalse);
      expect(reopened.preferences.columns, 8);
      expect(reopened.preferences.backdrop, isFalse);
      expect(jsonDecode(await file.readAsString())['version'], 2);
    });

    test('an active window refreshes the latest committed progress', () async {
      final other = Library(file);
      addTearDown(other.dispose);
      await Future.wait([library.load(), other.load()]);
      await library.saveProgress('tide-1', 12);
      expect(other.progress, isEmpty);

      await other.load();
      expect(other.progress['tide-1'], 12);
    });

    test(
      'older playback sessions cannot overwrite the current session',
      () async {
        final other = Library(file);
        addTearDown(other.dispose);
        await library.saveProgress('tide-1', 10);
        await Future.wait([library.load(), other.load()]);
        final sessions = await Future.wait([
          library.beginProgressSession('tide-1'),
          other.beginProgressSession('tide-1'),
        ]);
        final oldSession = sessions.first, currentSession = sessions.last;
        expect(currentSession.seconds, 10);
        expect(currentSession.revision, greaterThan(oldSession.revision));
        expect(
          await library.saveProgressForSession(
            'tide-1',
            99,
            oldSession.revision,
          ),
          isFalse,
        );
        expect(library.progress['tide-1'], 10);
        expect(
          await other.saveProgressForSession(
            'tide-1',
            12,
            currentSession.revision,
          ),
          isTrue,
        );
        final resumed = Library(file);
        addTearDown(resumed.dispose);
        await resumed.load();
        expect(resumed.progress['tide-1'], 12);
      },
    );

    test('starting an episode over resets only its owned checkpoint', () async {
      await library.saveProgress('tide-1', 12);
      await library.saveProgress('tide-2', 8);
      final old = await library.beginProgressSession('tide-1');
      final restarted = await library.beginProgressSession(
        'tide-1',
        resetProgress: true,
      );

      expect(restarted.revision, greaterThan(old.revision));
      expect(restarted.seconds, 0);
      expect(library.progress.containsKey('tide-1'), isFalse);
      expect(library.progress['tide-2'], 8);
      expect(
        await library.saveProgressForSession('tide-1', 12, old.revision),
        isFalse,
      );

      final reopened = Library(file);
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.progress, {'tide-2': 8});
      final saved =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(saved['progressSessionOwners']['tide-1'], restarted.revision);
    });

    test('repairing an older episode preserves viewing order', () async {
      await library.saveProgress('tide-1', 5);
      await library.saveProgress('tide-2', 8);
      final firstSession = await library.beginProgressSession('tide-1');
      await library.beginProgressSession('tide-2');
      expect(
        await library.saveProgressForSession(
          'tide-1',
          6,
          firstSession.revision,
          preserveOrder: true,
        ),
        isTrue,
      );
      final reopened = Library(file);
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.progress.keys, ['tide-1', 'tide-2']);
      expect(reopened.progress['tide-1'], 6);
    });

    test('cancelled selection cannot take over after waiting', () async {
      final other = Library(file);
      addTearDown(other.dispose);
      const id = 'tide-1';
      final owner = await library.beginProgressSession(id);
      var active = true;
      // Cancel from the preceding queued operation before the next lock.
      library.addListener(() => active = false);
      final saving = library.saveProgressForSession(id, 5, owner.revision);
      final selecting = other.beginProgressSession(id, isCurrent: () => active);
      await expectLater(selecting, throwsA(isA<ProgressSessionCancelled>()));
      expect(await saving, isTrue);
      final saved = jsonDecode(await file.readAsString());
      expect(saved['progressSessionSequence'], owner.revision);
      expect(saved['progressSessionOwners'], {id: owner.revision});
      final ok = await library.saveProgressForSession(id, 9, owner.revision);
      expect(ok, isTrue);
      await other.load();
      expect(other.progress[id], 9);
    });

    test('a cancelled temporary write cannot replace the library', () async {
      final owner = await library.beginProgressSession('tide-1');
      final original = await file.readAsBytes();
      final temp = File('${file.path}.tmp');
      await expectLater(
        library.beginProgressSession(
          'tide-1',
          isCurrent: () => !temp.existsSync(),
        ),
        throwsA(isA<ProgressSessionCancelled>()),
      );
      expect(await file.readAsBytes(), original);
      expect(await temp.exists(), isFalse);
      expect(
        await library.saveProgressForSession('tide-1', 7, owner.revision),
        isTrue,
      );
    });

    test('explicit collection states are idempotent across windows', () async {
      final other = Library(file);
      addTearDown(other.dispose);
      await Future.wait([library.load(), other.load()]);

      await library.setFavorite('tide', true);
      await other.setFavorite('tide', true);
      await library.setFollowing('roof', true);
      await other.setFollowing('roof', true);
      await library.setReservation('radio', true);
      await other.setReservation('radio', true);
      await other.load();
      expect(other.favorites, {'tide'});
      expect(other.following, {'roof'});
      expect(other.reserved, {'radio'});

      await other.setFavorite('tide', false);
      await other.setFollowing('roof', false);
      await other.setReservation('radio', false);
      expect(other.favorites, isEmpty);
      expect(other.following, isEmpty);
      expect(other.reserved, isEmpty);
    });

    test(
      'a Windows waiter reserves the next turn until it owns the data lock',
      () async {
        final owner = await File('${file.path}.lock')
            .open(mode: FileMode.append);
        try {
          await owner.lock(FileLock.exclusive, 0, 1);
          final waiting = Library.withLockedFile(file, () async {
            // Once the protected work starts a new waiter can reserve a turn,
            // but it still cannot enter the critical section.
            await owner.lock(FileLock.exclusive, 1, 2);
            await expectLater(
              owner.lock(FileLock.exclusive, 0, 1),
              throwsA(isA<FileSystemException>()),
            );
            await owner.unlock(1, 2);
          });
          var reserved = false;
          for (var i = 0; i < 100 && !reserved; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            try {
              await owner.lock(FileLock.exclusive, 1, 2);
            } on FileSystemException catch (error) {
              if (error.osError?.errorCode != 33) rethrow;
              reserved = true;
              break;
            }
            await owner.unlock(1, 2);
          }
          await owner.unlock(0, 1);
          await waiting;
          expect(reserved, isTrue);
        } finally {
          await owner.close();
        }
      },
      skip: !Platform.isWindows,
    );

    test(
      'read and write locking also serializes separate Dart isolates',
      () async {
        final path = file.path;
        final writing = Isolate.run(() async {
          final isolated = Library(File(path));
          await isolated.load();
          for (var seconds = 1; seconds <= 20; seconds++) {
            await isolated.saveProgress('tide-1', seconds);
          }
          isolated.dispose();
        });
        final reading = Future.wait([
          for (var i = 0; i < 20; i++) library.load(),
          library.setFavorite('tide', true),
        ]);
        await Future.wait([writing, reading]);

        final refreshed = Library(file);
        addTearDown(refreshed.dispose);
        await refreshed.load();
        expect(refreshed.favorites, {'tide'});
        expect(refreshed.progress['tide-1'], 20);
        expect(jsonDecode(await file.readAsString())['version'], 2);
      },
      skip: !Platform.isWindows,
    );

    test(
      'startup isolates damage once and preserves the next window’s write',
      () async {
        final other = Library(file);
        addTearDown(other.dispose);
        const damaged = '{"favorites":[';
        await file.writeAsString(damaged);
        await Future.wait([
          library.loadOrQuarantine(),
          other.setFavorite('tide', true),
          library.loadOrQuarantine(),
        ]);
        expect(library.favorites, {'tide'});
        expect(jsonDecode(await file.readAsString())['favorites'], ['tide']);
        final backup = await directory
            .list()
            .where((item) => item.path.startsWith('${file.path}.invalid-'))
            .single;
        expect(await File(backup.path).readAsString(), damaged);
      },
    );

    test(
      'newer library blocks reading and saving without moving the file',
      () async {
        const raw = '{"version":3,"favorites":["tide"]}';
        await file.writeAsString(raw);
        await expectLater(library.load(), throwsA(isA<NewerLibraryVersion>()));
        await expectLater(
          library.loadOrQuarantine(),
          throwsA(isA<NewerLibraryVersion>()),
        );
        await expectLater(
          library.toggleFavorite('radio'),
          throwsA(isA<NewerLibraryVersion>()),
        );
        await expectLater(
          library.importJson('{"favorites":[],"progress":{}}'),
          throwsA(isA<NewerLibraryVersion>()),
        );
        expect(await file.readAsString(), raw);
      },
    );

    test(
      'version 1 data migrates losslessly on the first successful write',
      () async {
        final original = jsonEncode({
          'version': 1,
          'preferences': {
            'columns': 4,
            'gap': 12,
            'backdrop': false,
            'autoNext': true,
          },
          'history': ['潮汐', '长街'],
          'following': ['roof'],
          'favorites': ['tide'],
          'reserved': ['radio'],
          'progress': {'tide-1': 12, 'train-2': 7},
        });
        await file.writeAsString(original);
        await library.load();

        expect(await file.readAsString(), original);
        expect(library.preferences.columns, 4);
        expect(library.preferences.gap, 12);
        expect(library.preferences.backdrop, isFalse);
        expect(library.preferences.autoNext, isTrue);
        expect(library.preferences.localOnly, isFalse);
        expect(library.history, ['潮汐', '长街']);
        expect(library.following, {'roof'});
        expect(library.favorites, {'tide'});
        expect(library.reserved, {'radio'});
        expect(library.progress, {'tide-1': 12, 'train-2': 7});

        await library.setFavorite('train', true);
        final migrated = jsonDecode(await file.readAsString());
        expect(migrated['version'], 2);
        expect(migrated['preferences'], jsonDecode(original)['preferences']);
        expect(migrated['history'], ['潮汐', '长街']);
        expect(migrated['following'], ['roof']);
        expect(migrated['favorites'], ['tide', 'train']);
        expect(migrated['reserved'], ['radio']);
        expect(migrated['progress'], {'tide-1': 12, 'train-2': 7});
        expect(migrated['progressSessionSequence'], 0);
        expect(migrated['progressSessionOwners'], isEmpty);
      },
    );

    test('invalid session metadata is never overwritten', () async {
      await library.beginProgressSession('tide-1');
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      for (final invalid in [
        {'progressSessionSequence': -1},
        {'progressSessionSequence': '1'},
        {
          'progressSessionOwners': {'tide-1': 2},
        },
        {
          'progressSessionOwners': {'bad id': 1},
        },
        {'version': 0},
      ]) {
        final raw = jsonEncode({...data, ...invalid});
        await file.writeAsString(raw);
        await expectLater(library.load(), throwsFormatException);
        await expectLater(
          library.beginProgressSession('tide-1'),
          throwsFormatException,
        );
        expect(await file.readAsString(), raw);
      }
    });

    test('failed migration leaves the version 1 source unchanged', () async {
      const original =
          '{"version":1,"favorites":[],"following":[],"reserved":[],"progress":{}}';
      await file.writeAsString(original);
      final blocker = Directory('${file.path}.tmp');
      await blocker.create();

      await expectLater(
        library.setFavorite('tide', true),
        throwsA(
          isA<FileSystemException>().having(
            libraryFailureMessage,
            'diagnostic',
            startsWith('写入片库临时文件失败'),
          ),
        ),
      );
      expect(await file.readAsString(), original);
      expect(library.favorites, isEmpty);

      await blocker.delete();
      await library.setFavorite('tide', true);
      expect(jsonDecode(await file.readAsString())['version'], 2);
    });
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
        expect(jsonDecode(await file.readAsString())['version'], 2);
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
