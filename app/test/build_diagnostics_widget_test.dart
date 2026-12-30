import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xingyu/build_identity.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/main.dart';
import 'package:xingyu/playback.dart';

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

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());
  final identity = BuildIdentity.parse(
    jsonEncode({
      'schemaVersion': 1,
      'kind': 'ci',
      'appVersion': '1.0.0+1',
      'commit': 'a' * 40,
      'run': '52578468012',
      'runAttempt': '2',
      'flutterVersion': '3.50.3',
      'frameworkRevision': 'b' * 40,
      'dartVersion': '3.13.0',
      'pubspecLockSha256': 'c' * 64,
      'sourceTreeSha256': 'd' * 64,
    }),
  );

  for (final size in [
    const Size(750, 404),
    const Size(1264, 681),
    const Size(1280, 720),
  ]) {
    testWidgets('long diagnostics remain selectable and scroll at $size', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final library = await Library.temporary();
      final player = _LongEvidencePlayback(library, catalog);
      await t.pumpWidget(
        Theater(
          home: Lounge(
            catalog: catalog,
            library: library,
            html: '',
            localOnly: true,
            player: player,
            buildIdentity: identity,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('action-3')));
      await t.pumpAndSettle();
      final button = find.text('诊断信息');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      final buttonContext = t.element(button);
      final focus = Focus.of(buttonContext);
      focus.requestFocus();
      await t.pump();
      await t.tap(button);
      await t.pumpAndSettle();
      final selectable = t.widget<SelectableText>(find.byType(SelectableText));
      expect(selectable.data, contains('a' * 40));
      expect(selectable.data, contains('尝试 16'));
      expect(selectable.data, contains('本会话首次失败'));
      expect(selectable.data, contains('重跑 2'));
      final scroll = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      );
      expect(scroll, findsOneWidget);
      await t.drag(scroll, const Offset(0, -2000));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(focus.hasFocus, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
