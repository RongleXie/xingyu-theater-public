import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show Image, RawImage, createLocalImageConfiguration;
import 'package:flutter_test/flutter_test.dart';

Future<void> loadVisualTestFonts() async {
  for (final (family, asset) in const [
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ('NotoSansSC', 'assets/fonts/NotoSansSC.ttf'),
    ('MaShanZheng', 'assets/fonts/MaShanZheng.ttf'),
  ]) {
    final loader = FontLoader(family)..addFont(rootBundle.load(asset));
    await loader.load();
  }
}

/// Resolves every onstage provider before asserting the actual painted images.
/// Waiting for ImageStream completion avoids timing a codec with a real sleep.
Future<void> expectDecodedVisualImages(
  WidgetTester tester, {
  bool requireImage = true,
}) async {
  final elements = find.byType(Image).evaluate().toList();
  if (elements.isEmpty) {
    if (requireImage) {
      fail('The screen must contain a real poster.');
    }
    return;
  }
  await tester.runAsync(() async {
    await Future.wait([
      for (final element in elements)
        _decode(
          (element.widget as Image).image,
          createLocalImageConfiguration(element),
        ),
    ]);
  });
  await tester.pump();

  final images = tester
      .widgetList<RawImage>(find.byType(RawImage))
      .map((widget) => widget.image)
      .toList();
  expect(images.length, elements.length);
  expect(images, everyElement(isNotNull));
  await tester.runAsync(() async {
    for (final image in images.whereType<ui.Image>().toSet()) {
      expect(image.width, greaterThan(1));
      expect(image.height, greaterThan(1));
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      expect(data, isNotNull);
      final bytes = data!;
      final stride = (bytes.lengthInBytes ~/ 1024).clamp(1, 1 << 30) * 4;
      final colors = <int>{};
      var opaqueSamples = 0;
      for (var i = 0; i + 3 < bytes.lengthInBytes; i += stride) {
        colors.add(bytes.getUint32(i));
        if (bytes.getUint8(i + 3) > 0) opaqueSamples++;
      }
      expect(opaqueSamples, greaterThan(0));
      expect(
        colors.length,
        greaterThan(16),
        reason: 'Poster must not be blank.',
      );
    }
  });
}

Future<void> _decode(
  ImageProvider provider,
  ImageConfiguration configuration,
) async {
  final stream = provider.resolve(configuration);
  final ready = Completer<void>();
  final listener = ImageStreamListener(
    (_, _) {
      if (!ready.isCompleted) ready.complete();
    },
    onError: (Object error, StackTrace? stack) {
      if (!ready.isCompleted) ready.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  try {
    await ready.future;
  } finally {
    stream.removeListener(listener);
  }
}

/// Supplies only the six explicit fixture URLs from bundled original posters.
/// An unexpected request fails even if the production errorBuilder hides it.
class VisualPosterClient implements HttpClient {
  VisualPosterClient(this.posters);

  final Map<Uri, Uint8List> posters;
  final requested = <Uri>[];
  final unexpected = <Uri>[];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requested.add(url);
    final bytes = posters[url];
    if (bytes == null) {
      unexpected.add(url);
      throw StateError('Unexpected visual fixture request $url');
    }
    return _PosterRequest(bytes);
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected HttpClient operation');
}

class _PosterRequest implements HttpClientRequest {
  _PosterRequest(this.bytes);
  final Uint8List bytes;

  @override
  HttpHeaders get headers => _PosterHeaders();

  @override
  Future<HttpClientResponse> close() async => _PosterResponse(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected poster request operation');
}

class _PosterHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected poster header operation');
}

class _PosterResponse extends Stream<List<int>> implements HttpClientResponse {
  _PosterResponse(this.bytes);
  final Uint8List bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected poster response operation');
}
