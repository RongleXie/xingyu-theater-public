import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/download_dialog_test_support.dart';
import 'support/visual_test_support.dart';

const _capture = ValueKey('visual-download-capture');
const _sizes = [Size(1264, 681), Size(1280, 720), Size(750, 404)];

enum _DownloadScreen {
  downloadManagement,
  downloadCompletedSearch,
  downloadCompletedNoMatch,
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadVisualTestFonts);

  for (final size in _sizes) {
    for (final screen in _DownloadScreen.values) {
      final name =
          '${screen.name}_${size.width.toInt()}x${size.height.toInt()}';
      downloadDialogTest('visual $name', (f) async {
        final tester = f.t;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        final oldHighlight = FocusManager.instance.highlightStrategy;
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        final oldClient = debugNetworkImageHttpClientProvider;
        final posters = VisualPosterClient({});
        debugNetworkImageHttpClientProvider = () => posters;
        try {
          await f.boot(captureKey: _capture);
          await f.settleDownloads();
          final queue = f.queueJson;
          final saved = f.jobsFile.readAsBytesSync();
          switch (screen) {
            case _DownloadScreen.downloadManagement:
              await f.openManagement();
              expect(f.rowIds, [
                for (var index = 0; index < 12; index++) downloadId(index),
                hiddenCompletedId,
                hiddenRunningId,
              ]);
              expect(find.text('12 项匹配'), findsOneWidget);
              expect(
                find.textContaining(downloadLongChineseTitle),
                findsOneWidget,
              );
              expect(find.byTooltip('删除下载'), findsWidgets);
              expect(
                tester
                    .widget<DropdownButton<String>>(
                      find.byKey(downloadFilterKey),
                    )
                    .value,
                'all',
              );
            case _DownloadScreen.downloadCompletedSearch:
              await f.openCompleted();
              await f.query('BRIGHT English');
              expect(f.rowIds, [downloadId(1)]);
              expect(find.text('1 项匹配'), findsOneWidget);
              expect(find.text(downloadLongEnglishTitle), findsOneWidget);
              expect(find.text('Episode TWO 山海'), findsOneWidget);
            case _DownloadScreen.downloadCompletedNoMatch:
              await f.openCompleted();
              await f.query('not-a-match');
              expect(f.rowIds, isEmpty);
              expect(find.text('0 项匹配'), findsOneWidget);
              expect(find.text('没有匹配的下载任务'), findsOneWidget);
          }
          if (screen != _DownloadScreen.downloadManagement) {
            expect(find.byKey(downloadFilterKey), findsNothing);
            expect(find.byTooltip('删除下载'), findsNothing);
            expect(
              tester
                  .widget<IconButton>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is IconButton && widget.tooltip == '清空搜索',
                    ),
                  )
                  .onPressed,
              isNotNull,
            );
          }
          expect(find.text('原顺序'), findsOneWidget);
          expect(find.textContaining('SECRET'), findsNothing);
          expect(find.textContaining('Hidden Episode'), findsNothing);

          final close = tester.widget<TextButton>(
            find.widgetWithText(TextButton, '关闭'),
          );
          close.focusNode!.requestFocus();
          await tester.pumpAndSettle();
          expect(close.focusNode!.hasFocus, isTrue);
          expect(
            tester
                .widget<TextField>(find.byKey(downloadQueryKey))
                .focusNode!
                .hasFocus,
            isFalse,
          );
          await expectDecodedVisualImages(tester, requireImage: false);
          await tester.pumpAndSettle();

          final context = tester.element(find.byKey(downloadQueryKey));
          expect(MediaQuery.textScalerOf(context).scale(16), 16);
          expect(MediaQuery.devicePixelRatioOf(context), 1);
          expect(MediaQuery.viewInsetsOf(context), EdgeInsets.zero);
          expect(tester.getSize(find.byKey(_capture)), size);
          expect(f.networkCalls, 0);
          expect(posters.requested, isEmpty);
          expect(posters.unexpected, isEmpty);
          expect(f.openedFiles, isEmpty);
          expect(f.player.episode, isNull);
          expect(f.queueJson, queue);
          expect(f.jobsFile.readAsBytesSync(), saved);
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byKey(_capture),
            matchesGoldenFile('goldens/$name.png'),
          );
          await f.close();
        } finally {
          imageCache.clear();
          imageCache.clearLiveImages();
          debugNetworkImageHttpClientProvider = oldClient;
          FocusManager.instance.highlightStrategy = oldHighlight;
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }
      });
    }
  }
}
