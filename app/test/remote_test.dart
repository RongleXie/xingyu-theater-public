import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/remote.dart';

void main() {
  late RemoteServer server;
  late HttpClient client;
  late Uri link;
  late Map<String, dynamic> state;
  late List<String> actions;
  String? session;

  setUp(() {
    session = null;
    actions = [];
    client = HttpClient()..findProxy = (_) => 'DIRECT';
    state = {
      'generation': 0,
      'playing': false,
      'episode': null,
      'items': [
        {
          'episodes': [
            {'id': 'one'},
            {'id': 'two'},
          ],
        },
      ],
    };
  });

  Future<void> start({
    bool expiredPin = false,
    bool expiredSession = false,
  }) async {
    server = RemoteServer(
      html: '<html>星屿剧场</html>',
      posters: () async => {'tide': 'picture'},
      pairLifetime: expiredPin ? Duration.zero : const Duration(minutes: 2),
      sessionLifetime: expiredSession
          ? Duration.zero
          : const Duration(hours: 1),
      snapshot: () => state,
      command: (action, episode, generation) async {
        actions.add(action);
        if (action == 'select' || action == 'next') {
          state['episode'] = episode ?? 'two';
          state['generation'] = generation + 1;
        }
        if (action == 'cancelSpeed') {
          state['speedPending'] = false;
          state['speedNotice'] = '已取消倍速操作';
        }
        state['playing'] = action != 'pause' && action != 'cancelSpeed';
      },
    );
    addTearDown(server.stop);
    await server.start(InternetAddress.loopbackIPv4);
    link = Uri.parse(server.pairingUrl);
  }

  tearDown(() => client.close(force: true));

  Future<Map<String, dynamic>> post(
    String route, {
    Map<String, dynamic> body = const {},
    String? origin,
    int status = 200,
    String? raw,
  }) async {
    final request = await client.postUrl(link.resolve('/v1/$route'));
    request.headers.contentType = ContentType.json;
    request.headers.set('origin', origin ?? link.origin);
    if (session != null) {
      request.headers.set('authorization', 'Bearer $session');
    }
    final bytes = utf8.encode(raw ?? jsonEncode(body));
    request.contentLength = bytes.length;
    request.add(bytes);
    final response = await request.close();
    final result = jsonDecode(
      await response.transform(utf8.decoder).join(),
    ) as Map<String, dynamic>;
    expect(response.statusCode, status, reason: route);
    if (status != 200) expect(result['error'], isA<String>());
    return result;
  }

  Future<void> pair() async {
    final result = await post('pair', body: {'pin': link.fragment});
    session = result['session'] as String;
    expect(session, isNot(link.fragment));
    expect(server.pairingUrl, isEmpty);
  }

  test('posters are available to a paired phone', () async {
    await start();
    await post('posters', status: 401);
    await pair();
    expect((await post('posters'))['images'], {'tide': 'picture'});
  });
  test('bind requires an explicit LAN address', () {
    expect(RemoteServer.isLocal(InternetAddress.anyIPv4), isFalse);
    expect(RemoteServer.isLocal(InternetAddress.loopbackIPv6), isFalse);
    expect(RemoteServer.isLocal(InternetAddress('192.168.0.3')), isTrue);
    expect(RemoteServer.isLocal(InternetAddress('172.16.0.3')), isTrue);
    expect(RemoteServer.isLocal(InternetAddress('172.32.0.3')), isFalse);
  });

  test(
    'pairing is one use, same origin, revocable and isolated from a restart',
    () async {
      await start();
      expect(server.paired, isFalse);
      final page = await (await client.getUrl(link.removeFragment())).close();
      expect(page.headers.value('cache-control'), 'no-store');
      final html = await page.transform(utf8.decoder).join();
      expect(html, contains('星屿剧场'));
      expect(html, isNot(contains(link.fragment)));
      await post('state', status: 401);
      await post(
        'pair',
        origin: 'http://wrong.local',
        body: {'pin': link.fragment},
        status: 403,
      );
      await post('pair', body: {'pin': 'wrong'}, status: 401);
      await pair();
      expect(server.paired, isTrue);
      await post('pair', body: {'pin': link.fragment}, status: 401);
      await post('state', origin: 'http://wrong.local', status: 403);
      await post('revoke');
      expect(server.paired, isFalse);
      await post('state', status: 401);
      await server.stop();
      await server.start(InternetAddress.loopbackIPv4);
      final oldLink = link;
      link = Uri.parse(server.pairingUrl);
      expect(link.fragment, isNot(oldLink.fragment));
      await post('state', status: 401);
      await post('pair', body: {'pin': oldLink.fragment}, status: 401);
    },
  );
  test('cancel speed is an explicit valid command', () async {
    await start();
    await pair();
    state['episode'] = 'one';
    state['generation'] = 1;
    state['speedPending'] = true;
    final result = await post(
      'command',
      body: {'action': 'cancelSpeed', 'generation': 1},
    );
    expect(result['speedPending'], isFalse);
    expect(result['speedNotice'], '已取消倍速操作');
    expect(actions, ['cancelSpeed']);
  });

  test('expired pairing is not advertised', () async {
    await start(expiredPin: true);
    expect(server.pairingUrl, isEmpty);
    expect(server.acceptingPair, isFalse);
    expect(server.paired, isFalse);
  });

  test('expired sessions lose access', () async {
    await start(expiredSession: true);
    await pair();
    expect(server.paired, isFalse);
    await post('state', status: 401);
  });

  test(
    'local state, fresh selection and playback commands share one generation',
    () async {
      await start();
      await pair();
      await post(
        'command',
        body: {'action': 'select', 'episode': 'one', 'generation': 0},
      );
      await post(
        'command',
        body: {'action': 'pause', 'generation': 0},
        status: 409,
      );
      final paused = await post(
        'command',
        body: {'action': 'pause', 'generation': 1},
      );
      expect(paused['playing'], isFalse);
      await post('command', body: {'action': 'play', 'generation': 1});
      final next = await post(
        'command',
        body: {'action': 'next', 'generation': 1},
      );
      expect(next['episode'], 'two');
      expect(next['generation'], 2);
      state['position'] = 12;
      expect((await post('state'))['position'], 12);
      expect(actions, ['select', 'pause', 'play', 'next']);
    },
  );

  test(
    'malformed, oversized and invalid commands have no side effects',
    () async {
      await start();
      await pair();
      await post('command', raw: '{', status: 400);
      await post('command', raw: '[]', status: 400);
      await post(
        'command',
        body: {'action': 'unknown', 'generation': 0},
        status: 400,
      );
      await post(
        'command',
        body: {'action': 'play', 'generation': 0},
        status: 409,
      );
      await post(
        'command',
        body: {'action': 'select', 'episode': 'missing', 'generation': 0},
        status: 400,
      );
      await post(
        'command',
        body: {'action': 'select', 'episode': 'one', 'generation': '0'},
        status: 400,
      );
      await post(
        'command',
        body: {
          'action': 'select',
          'episode': 'one',
          'generation': 0,
          'extra': true,
        },
        status: 400,
      );
      await post('command', raw: 'x' * 1025, status: 413);
      expect(actions, isEmpty);
    },
  );
}
