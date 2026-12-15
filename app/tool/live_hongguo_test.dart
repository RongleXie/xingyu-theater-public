import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/hongguo.dart';

// Opt in explicitly. No cookie, account or disk storage is used.
void main() {
  test('Hongguo public ranks, listed episodes and MP4 preview', () async {
    const source = HongguoSource();
    final ranks = await loadHongguoRanks(source);
    expect(ranks.failed, isEmpty);
    expect(ranks.bySlug, hasLength(8));
    final cards = ranks.cards;
    expect(cards, isNotEmpty);
    final ids = <String>{};
    for (final slug in hongguoRanks.keys) {
      final list = ranks.bySlug[slug]!;
      expect(list, isNotEmpty);
      ids.addAll(list.map((card) => card.id));
      debugPrint('$slug · ${list.length}');
    }
    expect(cards.map((card) => card.id), orderedEquals(ids));
    debugPrint('Eight ranks · ${cards.length} distinct series');
    for (final card in cards.take(5)) {
      var stage = 'detail';
      try {
        final input = hongguoDetailUri(card.id).toString();
        final drama = await source.detail(parseHongguoId(input)!);
        expect(drama.title, card.title);
        stage = 'preview';
        final url = await source.resolve(drama.episodes.first);
        expect(url.host, 'hongguoduanju.com');
        stage = 'MP4 range';
        final range = await _verifyRange(url);
        debugPrint(
          '${drama.title} · ${drama.episodes.length} listed · first preview HTTP 206 · $range',
        );
        return;
      } on HongguoNoEpisodes {
        debugPrint('${card.title} · no episodes listed');
      } on FormatException catch (error) {
        debugPrint('${card.title} · $stage · ${error.message}');
      } on IOException catch (error) {
        debugPrint('${card.title} · $stage · $error');
      } on TimeoutException {
        debugPrint('${card.title} · $stage timed out');
      }
    }
    fail('No public first-episode preview passed the range check');
  }, timeout: const Timeout(Duration(minutes: 6)));
}

Future<String> _verifyRange(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-4095');
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw HttpException('Preview unavailable (HTTP ${response.statusCode})');
    }
    expect(response.statusCode, HttpStatus.partialContent);
    final range = response.headers.value(HttpHeaders.contentRangeHeader);
    expect(range, startsWith('bytes 0-4095/'));
    expect(response.headers.contentType?.mimeType, 'video/mp4');
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      expect(bytes.length + chunk.length, lessThanOrEqualTo(4096));
      bytes.addAll(chunk);
    }
    expect(bytes, hasLength(4096));
    expect(String.fromCharCodes(bytes, 4, 8), 'ftyp');
    return range!;
  } finally {
    client.close(force: true);
  }
}
