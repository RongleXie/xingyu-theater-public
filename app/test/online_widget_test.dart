import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/online.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/remote.dart';

import 'support/test_decoder.dart';

class _Source implements OnlineSource {
  final loads = <Completer<List<Drama>>>[];

  @override
  Future<List<Drama>> load() {
    final load = Completer<List<Drama>>();
    loads.add(load);
    return load.future;
  }

  @override
  Future<Uri> resolve(Episode episode) =>
      throw StateError('No player expected');
}

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  final show = Drama.online(
    id: 'blender-test',
    title: '奇境漫游',
    genre: '动画短片',
    pinyin: 'qi jing man you',
    summary: '远方群山之间的故事',
    episodes: [
      Episode.online(
        id: 'blender-spring',
        title: 'Spring',
        remoteId: 'spring',
        originalTitle: 'Spring - Blender Open Movie',
        sourceUrl: Uri.https('video.blender.org', '/videos/watch/spring'),
      ),
    ],
  );

  Future<_Source> boot(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final source = _Source();
    final library = await Library.temporary();
    await t.pumpWidget(
      Theater(
        home: Lounge(
          catalog: catalog,
          library: library,
          player: Playback(
            library,
            catalog,
            source: source,
            factory: (_) => TestDecoder(),
          ),
          html: '',
          source: source,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(source.loads, isEmpty);
    await t.tap(find.byKey(const ValueKey('onlineOpen')));
    await t.pump();
    expect(find.text('加载中'), findsOneWidget);
    expect(source.loads, hasLength(1));
    return source;
  }

  testWidgets(
    'opt-in catalogue searches original names, displays attribution and preserves local browsing',
    (t) async {
      final source = await boot(t, const Size(1280, 720));
      source.loads.single.complete([show]);
      await t.pumpAndSettle();
      expect(find.textContaining('完整短片'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'unknown');
      await t.pumpAndSettle();
      expect(find.text('没有找到匹配的在线短片'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Spring');
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey(show.id)));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('blender-spring')), findsOneWidget);
      expect(find.textContaining('离线演示'), findsNothing);
      await t.tap(find.text('来源与许可'));
      await t.pumpAndSettle();
      expect(find.text('Spring - Blender Open Movie'), findsOneWidget);
      expect(find.textContaining('CC BY'), findsWidgets);
      expect(
        find.text('https://video.blender.org/videos/watch/spring'),
        findsOneWidget,
      );
      await t.tap(find.text('关闭'));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
      await t.tap(find.text('返回发现'));
      await t.pumpAndSettle();
      expect(find.text('热门剧'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('action-2')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Spring');
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
      expect(find.byKey(const ValueKey('lantern')), findsNothing);
    },
  );

  testWidgets(
    'failed refresh keeps the last list until a successful empty response',
    (t) async {
      final source = await boot(t, const Size(1280, 720));
      source.loads.single.complete([show]);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Spring');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('onlineReload')));
      await t.pump();
      expect(find.textContaining('正在刷新'), findsOneWidget);
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Spring',
      );
      source.loads.last.completeError(const SocketException('offline'));
      await t.pumpAndSettle();
      expect(find.text('刷新失败，仍显示上次获取的片单'), findsOneWidget);
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Spring',
      );
      await t.tap(find.text('重试'));
      await t.pump();
      source.loads.last.complete([]);
      await t.pumpAndSettle();
      expect(find.text('当前没有可播放的在线短片'), findsOneWidget);
      expect(find.byKey(ValueKey(show.id)), findsNothing);
      expect(source.loads, hasLength(3));
    },
  );

  testWidgets(
    'phone playback of an offline episode keeps the first online response',
    (t) async {
      final source = await boot(t, const Size(1280, 720));
      final dynamic state = t.state(find.byType(Lounge));
      final remote = state.remote as RemoteServer;
      final generation = remote.snapshot()['generation'] as int;
      await remote.command('select', 'lantern-2', generation);
      await t.pump();
      expect(find.text('test video'), findsOneWidget);
      source.loads.single.complete([show]);
      await t.pumpAndSettle();
      expect(remote.snapshot()['episode'], 'lantern-2');
      expect(remote.snapshot()['playing'], isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('lantern-2')), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
      expect(find.text('当前没有可播放的在线短片'), findsNothing);
      expect(source.loads, hasLength(1));
    },
  );

  testWidgets(
    'opening cached collection during refresh keeps the selected episode stable',
    (t) async {
      final source = await boot(t, const Size(1280, 720));
      source.loads.single.complete([show]);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('onlineReload')));
      await t.pump();
      await t.tap(find.byKey(ValueKey(show.id)));
      await t.pump();
      source.loads.last.complete([]);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('blender-spring')), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
    },
  );

  testWidgets(
    'slow responses after leaving are ignored and an empty or failed request can be retried',
    (t) async {
      final source = await boot(t, const Size(640, 360));
      await t.tap(find.text('返回发现'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('onlineOpen')));
      await t.pump();
      source.loads.first.complete([show]);
      await t.pump();
      expect(find.text('加载中'), findsOneWidget);
      source.loads.last.completeError(const SocketException('offline'));
      await t.pumpAndSettle();
      expect(find.text('暂时无法连接在线片库'), findsOneWidget);
      await t.tap(find.text('重试'));
      await t.pump();
      source.loads.last.complete([]);
      await t.pumpAndSettle();
      expect(find.text('当前没有可播放的在线短片'), findsOneWidget);
      await t.tap(find.text('刷新'));
      await t.pump();
      source.loads.last.complete([show]);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(show.id)), findsOneWidget);
      expect(source.loads, hasLength(4));
      expect(t.takeException(), isNull);
    },
  );
}
