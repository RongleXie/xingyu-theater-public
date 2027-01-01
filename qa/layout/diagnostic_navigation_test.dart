import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/build_identity.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';

// The coordinator copies these bytes into the reserved app/test path.
// This identity is a fixture and supplies no native identity evidence.
const _prefix = 'DIAGNOSTIC_LAYOUT ';
const _identityJson = String.fromEnvironment('QA_LAYOUT_IDENTITY');

class _LongEvidencePlayback extends Playback {
  _LongEvidencePlayback(super.library, super.catalog);

  @override
  String get playbackEvidenceSummary {
    final attempts = [
      for (var index = 1; index <= 16; index++)
        PlaybackAttemptSummary(
          attempt: index,
          parentAttempt: index == 1 ? null : index - 1,
          player: 1,
          backend: index,
          generation: index,
          origin: PlaybackOrigin.hongguo,
          action: PlaybackAttemptAction.retry,
          startedElapsedUs: index * 100000,
          endedElapsedUs: index * 100000 + 1000,
          resumed: true,
          clockAdvanced: false,
          outcome: PlaybackAttemptOutcome.failed,
          stage: PlaybackStage.initialize,
          failureKind: PlaybackFailureKind.timeout,
        ),
    ];
    return PlaybackEvidenceReport(
      samples: const [],
      attempts: attempts,
      samplesTruncated: 200,
      attemptsTruncated: 30,
      firstFailure: PlaybackFailureEvidence(attempts.first, const [], 0),
    ).summary;
  }
}

class _NoNetwork extends HttpOverrides {
  int attempts = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('layoutNetworkRefused');
  }
}

Finder _button(String text) => find.widgetWithText(TextButton, text);

bool _ownsFocus(Finder finder) {
  final targets = finder.evaluate().toSet();
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  var owns = targets.contains(context);
  context.visitAncestorElements((element) {
    owns = owns || targets.contains(element);
    return !owns;
  });
  return owns;
}

double _offset(WidgetTester tester) {
  final scroll = find.byType(RawScrollbar);
  if (scroll.evaluate().isEmpty) return 0;
  final controller = tester.widget<RawScrollbar>(scroll.first).controller;
  return controller != null && controller.hasClients ? controller.offset : 0;
}

Map<String, Object?> _measurement(
  WidgetTester tester,
  String stage, {
  Finder? target,
  Offset? point,
}) {
  Rect? rect;
  var hit = false;
  if (target != null && target.evaluate().length == 1) {
    final box = tester.renderObject<RenderBox>(target);
    rect = box.localToGlobal(Offset.zero) & box.size;
    if (point != null) {
      hit = tester.hitTestOnBinding(point).path.any((e) => e.target == box);
    }
  }
  final edits = find.byType(EditableText);
  final edit = edits.evaluate().length == 1
      ? tester.widget<EditableText>(edits)
      : null;
  return {
    'stage': stage,
    'rect': rect == null
        ? null
        : [rect.left, rect.top, rect.width, rect.height],
    'point': point == null ? null : [point.dx, point.dy],
    'containsPoint': point != null && rect != null && rect.contains(point),
    'hit': hit,
    'scrollOffset': _offset(tester),
    'dialog': find.byType(AlertDialog).evaluate().isNotEmpty,
    'settings': find.text('界面与播放').evaluate().isNotEmpty,
    'targetFocus': target != null && _ownsFocus(target),
    'textFocus': edit?.focusNode.hasFocus ?? false,
    'selectionBase': edit?.controller.selection.baseOffset ?? -1,
    'selectionExtent': edit?.controller.selection.extentOffset ?? -1,
    'textLength': edit?.controller.text.length ?? 0,
  };
}

Future<void> _mouse(WidgetTester tester, Offset point) async {
  final mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryMouseButton,
  );
  await mouse.addPointer(location: point);
  await mouse.moveTo(point);
  await mouse.down(point);
  await tester.pump(const Duration(milliseconds: 80));
  await mouse.up();
  await tester.pump(const Duration(milliseconds: 800));
  await mouse.removePointer();
}

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _activateByKeyboard(WidgetTester tester, Finder target) async {
  // Finders observe normal Tab/Enter navigation without moving focus.
  for (var count = 0; count < 160; count++) {
    if (_ownsFocus(target)) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      return;
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }
  fail('layoutKeyboardTargetUnreachable');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final identity = BuildIdentity.parse(
    utf8.decode(base64Decode(_identityJson)),
  );
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  final cases = <(String, Size, bool, bool, double)>[
    ('primaryShort', const Size(1264, 681), false, false, 1),
    ('longDiagnostic', const Size(1264, 681), true, false, 1),
    ('storageNotice', const Size(1264, 681), false, true, 1),
    ('textScale112', const Size(1264, 681), false, false, 1.12),
    ('smallReachability', const Size(750, 404), false, false, 1),
    ('largeReachability', const Size(1280, 720), false, false, 1),
    ('noticeRemoved', const Size(1264, 681), false, true, 1),
  ];
  for (final (name, size, long, noticeInitially, scale) in cases) {
    testWidgets('qa diagnostic layout $name', (tester) async {
      final rows = <Map<String, Object?>>[];
      final fontLengths = <int>[];
      final notice = ValueNotifier<String?>(
        noticeInitially ? '个人片库暂不可写，改动仅在当前窗口有效' : null,
      );
      final network = _NoNetwork();
      final oldHttp = HttpOverrides.current;
      final oldPlatform = debugDefaultTargetPlatformOverride;
      var copied = '';
      var copyCalls = 0;
      var completed = false;
      var cleaned = false;
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        HttpOverrides.global = network;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copyCalls++;
              copied = (call.arguments as Map)['text'] as String;
              return null;
            }
            if (call.method == 'Clipboard.getData') return {'text': copied};
            if (call.method == 'Clipboard.hasStrings') {
              return {'value': copied.isNotEmpty};
            }
            return null;
          },
        );
        expect(identity.isCi, isTrue);
        for (final (family, asset) in const [
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ('NotoSansSC', 'assets/fonts/NotoSansSC.ttf'),
          ('MaShanZheng', 'assets/fonts/MaShanZheng.ttf'),
        ]) {
          final bytes = await rootBundle.load(asset);
          fontLengths.add(bytes.lengthInBytes);
          expect(bytes.lengthInBytes, greaterThan(1000));
          await (FontLoader(family)..addFont(Future.value(bytes))).load();
        }
        final library = await Library.temporary();
        final player = long ? _LongEvidencePlayback(library, catalog) : null;
        await tester.pumpWidget(
          Theater(
            home: ValueListenableBuilder<String?>(
              valueListenable: notice,
              builder: (context, value, child) => Lounge(
                catalog: catalog,
                library: library,
                html: '',
                localOnly: true,
                enableHongguo: true,
                storageNotice: value,
                player: player,
                buildIdentity: identity,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          Localizations.localeOf(tester.element(find.byType(Lounge))),
          const Locale('zh', 'CN'),
        );
        expect(
          Theme.of(tester.element(find.byType(Lounge))).platform,
          TargetPlatform.windows,
        );
        expect(find.text('仅使用本地片库'), findsNothing);
        rows.add(_measurement(tester, 'home'));
        if (name == 'noticeRemoved') {
          expect(find.text(notice.value!), findsOneWidget);
          notice.value = null;
          await tester.pumpAndSettle();
          expect(find.text('个人片库暂不可写，改动仅在当前窗口有效'), findsNothing);
          rows.add(_measurement(tester, 'noticeRemoved'));
        }
        final settings = find.byKey(const ValueKey('action-3'));
        final diagnostic = _button('诊断信息');
        if (name == 'primaryShort') {
          await tester.pump(const Duration(seconds: 6));
          rows.add(
            _measurement(
              tester,
              'settingsTarget',
              target: settings,
              point: const Offset(1183, 60),
            ),
          );
          expect(rows.last['containsPoint'], isTrue);
          expect(rows.last['hit'], isTrue);
          await _mouse(tester, const Offset(1183, 60));
          rows.add(_measurement(tester, 'settingsOpened', target: diagnostic));
          expect(find.text('界面与播放'), findsOneWidget);
          rows.add(
            _measurement(
              tester,
              'trackTarget',
              target: find.byType(RawScrollbar),
              point: const Offset(1259, 625),
            ),
          );
          await _mouse(tester, const Offset(1259, 625));
          rows.add(_measurement(tester, 'trackScrolled', target: diagnostic));
          expect(_offset(tester), greaterThan(0));
          rows.add(
            _measurement(
              tester,
              'diagnosticTarget',
              target: diagnostic,
              point: const Offset(124, 501),
            ),
          );
          expect(rows.last['containsPoint'], isTrue);
          expect(rows.last['hit'], isTrue);
          await _mouse(tester, const Offset(124, 501));
        } else {
          await _activateByKeyboard(tester, settings);
          rows.add(_measurement(tester, 'settingsOpened', target: diagnostic));
          expect(find.text('界面与播放'), findsOneWidget);
          await _activateByKeyboard(tester, diagnostic);
        }
        rows.add(
          _measurement(
            tester,
            'dialogOpened',
            target: find.byType(AlertDialog),
          ),
        );
        expect(find.byType(AlertDialog), findsOneWidget);
        final text = tester
            .widget<SelectableText>(find.byType(SelectableText))
            .data!;
        expect(text.split('\n').take(7).join('\n'), identity.diagnosticSummary);
        if (long) expect(text, contains('尝试 16'));
        if (name == 'primaryShort') {
          rows.add(
            _measurement(
              tester,
              'textTarget',
              target: find.byType(EditableText),
              point: const Offset(380, 235),
            ),
          );
          expect(rows.last['containsPoint'], isTrue);
          expect(rows.last['hit'], isTrue);
          await _mouse(tester, const Offset(380, 235));
        } else {
          for (var count = 0; count < 12; count++) {
            if (tester
                .widget<EditableText>(find.byType(EditableText))
                .focusNode
                .hasFocus) {
              break;
            }
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
          }
        }
        rows.add(
          _measurement(
            tester,
            'textFocused',
            target: find.byType(EditableText),
          ),
        );
        expect(rows.last['textFocus'], isTrue);
        await _chord(tester, LogicalKeyboardKey.keyA);
        rows.add(
          _measurement(tester, 'selected', target: find.byType(EditableText)),
        );
        final selection = tester
            .widget<EditableText>(find.byType(EditableText))
            .controller
            .selection;
        expect(selection.start, 0);
        expect(selection.end, text.length);
        await _chord(tester, LogicalKeyboardKey.keyC);
        rows.add(
          _measurement(tester, 'copied', target: find.byType(EditableText)),
        );
        expect(copyCalls, 1);
        expect(copied, text);
        if (name == 'primaryShort') {
          rows.add(
            _measurement(
              tester,
              'barrierTarget',
              target: find.byType(AlertDialog),
              point: const Offset(20, 515),
            ),
          );
          expect(rows.last['containsPoint'], isFalse);
          await _mouse(tester, const Offset(20, 515));
        } else {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        rows.add(_measurement(tester, 'dialogClosed', target: diagnostic));
        expect(find.byType(AlertDialog), findsNothing);
        expect(_ownsFocus(diagnostic), isTrue);
        final back = _button('返回发现');
        if (name == 'primaryShort') {
          rows.add(
            _measurement(
              tester,
              'returnTarget',
              target: back,
              point: const Offset(128, 631),
            ),
          );
          expect(rows.last['containsPoint'], isTrue);
          expect(rows.last['hit'], isTrue);
          await _mouse(tester, const Offset(128, 631));
        } else {
          await _activateByKeyboard(tester, back);
        }
        rows.add(_measurement(tester, 'homeRestored'));
        expect(find.text('界面与播放'), findsNothing);
        expect(_offset(tester), 0);
        expect(tester.takeException(), isNull);
        expect(network.attempts, 0);
        completed = true;
      } finally {
        try {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          cleaned = true;
        } finally {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.resetDevicePixelRatio();
          tester.view.resetPhysicalSize();
          debugDefaultTargetPlatformOverride = oldPlatform;
          HttpOverrides.global = oldHttp;
          notice.dispose();
          // ignore: avoid_print
          print(
            _prefix +
                jsonEncode({
                  'case': name,
                  'width': size.width.toInt(),
                  'height': size.height.toInt(),
                  'textScale': scale,
                  'fontLengths': fontLengths,
                  'copyCalls': copyCalls,
                  'networkAttempts': network.attempts,
                  'completed': completed,
                  'cleaned': cleaned,
                  'rows': rows,
                }),
          );
        }
      }
    });
  }
}
