import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/online.dart';

// Opt in with flutter test tool/live_source_test.dart. No movie is saved.
void main() {
  test('licensed directory, episode queries and real MP4 ranges', () async {
    const source = BlenderSource();
    final shows = await source.load();
    expect(shows, isNotEmpty);
    final bundled = Catalog.parse(
      await File('assets/catalog.json').readAsString(),
    );
    final catalog = bundled.mergeOnline(shows);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    addTearDown(() => client.close(force: true));
    for (final show in shows) {
      for (final episode in show.episodes) {
        expect(catalog.search(episode.title), contains(show));
        final uri = await source.resolve(episode);
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-4095');
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        expect(response.statusCode, HttpStatus.partialContent);
        final header = response.headers.value(HttpHeaders.contentRangeHeader);
        expect(header, startsWith('bytes 0-4095/'));
        final chunk = await response.fold<List<int>>(
          <int>[],
          (a, b) => a..addAll(b),
        );
        expect(chunk, hasLength(4096));
        expect(String.fromCharCodes(chunk, 4, 8), 'ftyp');
        // ignore: avoid_print
        print('CC BY ${episode.title} · ${uri.pathSegments.last} · $header');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
