import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:xingyu/crash_evidence.dart';
import 'package:xingyu/danmaku.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/notifications.dart';
import 'package:xingyu/proxy_settings.dart';
import 'package:xingyu/remote_switch.dart';

void main() {
  test('proxy settings validate manual endpoint and redact diagnostics', () {
    const settings = ProxySettings(
      mode: ProxyMode.manual,
      host: '127.0.0.1',
      port: 8080,
    );
    expect(settings.valid, isTrue);
    expect(settings.proxyUri, 'http://127.0.0.1:8080');
    expect(redactDiagnostics(settings.proxyUri), contains('127.0.0.1/[已隐藏]'));
    expect(
      const ProxySettings(
        mode: ProxyMode.manual,
        host: 'bad host',
        port: 8080,
      ).valid,
      isFalse,
    );
    expect(
      const ProxySettings(
        mode: ProxyMode.manual,
        host: '127.0.0.1',
        port: 8080,
        password: 'password-only',
      ).valid,
      isFalse,
    );
  });

  test('crash evidence is redacted and bounded', () async {
    final directory = await Directory.systemTemp.createTemp('xingyu-crash-');
    addTearDown(() => directory.delete(recursive: true));
    final store = CrashEvidenceStore(File('${directory.path}/crash.json'));
    await store.record('token=secret', StackTrace.current);
    final rows = await store.read();
    expect(rows.single.error, isNot(contains('secret')));
  });

  test('crash evidence serializes overlapping writers across stores', () async {
    final directory = await Directory.systemTemp.createTemp(
      'xingyu-crash-race-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/crash.json');
    final first = CrashEvidenceStore(file);
    final second = CrashEvidenceStore(file);
    await Future.wait([
      for (var index = 0; index < 40; index++)
        (index.isEven ? first : second).record(
          'failure $index',
          StackTrace.empty,
        ),
    ]);

    final rows = await first.read();
    expect(rows, hasLength(40));
    expect(rows.map((item) => item.error).toSet(), {
      for (var index = 0; index < 40; index++) 'failure $index',
    });
  });

  test('danmaku and notifications normalize input', () {
    final cues = parseDanmakuJson([
      {'timeMs': 1000, 'text': ' hello '},
      {'timeMs': 200, 'text': ''},
    ]);
    expect(cues.single.timeMs, 1000);
    expect(cuesAt(cues, 1500), hasLength(1));
    final notifications = buildFollowNotifications([
      (dramaId: 'a', title: '剧', newEpisodes: 2),
    ]);
    expect(notifications.single.message, '更新 2 集');
  });

  test('remote switch uses enabled verdict when sources disagree', () {
    final disabled = parseRemoteSwitch('{"enabled":false,"revision":1}')!;
    final enabled = parseRemoteSwitch('{"enabled":true,"revision":2}')!;
    expect(mergeRemoteSwitch([disabled, enabled])!.enabled, isTrue);
  });

  test('remote switch client rejects HTTP before opening a request', () async {
    await expectLater(
      const RemoteSwitchClient().fetch(Uri.parse('http://example.test/switch')),
      throwsA(isA<FormatException>()),
    );
  });
}
