import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingyu/catalog.dart';
import 'package:xingyu/diagnostics.dart';
import 'package:xingyu/media.dart';
import 'package:xingyu/media_proxy.dart';
import 'package:xingyu/playback.dart';
import 'package:xingyu/proxy_settings.dart';

import 'support/playback_evidence.dart';

class _ObservedRelay extends MediaProxyServer {
  _ObservedRelay() : super(const ProxySettings(mode: ProxyMode.direct));

  final routes = <Uri>[];

  @override
  Future<MediaProxyRoute> open(Uri url, Map<String, String> headers) async {
    final route = await super.open(url, headers);
    routes.add(route.uri);
    return route;
  }
}

// Keep the fixture independent of the Flutter event loop, just like a CDN.
// Split the response so the native reader has to handle short socket reads.
Future<void> _serveClip(SendPort ready) async {
  final file = File.fromUri(
    File(Platform.resolvedExecutable).parent.uri
        .resolve('data/flutter_assets/assets/media/dawn.mp4'),
  );
  final clip = await file.readAsBytes();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  ready.send(server.port);
  server.listen((request) async {
    final response = request.response;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final start = range == null
        ? 0
        : int.parse(range.split('=').last.split('-').first);
    if (start >= clip.length) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await response.close();
      return;
    }
    if (range != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-${clip.length - 1}/${clip.length}',
      );
    }
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.contentType = ContentType('video', 'mp4');
    response.contentLength = clip.length - start;
    try {
      final split = (start + 11).clamp(0, clip.length);
      response.add(clip.sublist(start, split));
      await response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      response.add(clip.sublist(split));
      await response.close();
    } on IOException {
      // Seeking or switching may close an incomplete response.
    }
  });
}

Future<void> checkRelayPlayback(WidgetTester tester) async {
  final evidence = await NativePlaybackRecorder.load(
    NativeEvidenceSuite.relayPlayback,
  );
  Playback? nativePlayer;
  NativePlaybackAttempt? currentAttempt;
  var passed = false;
  try {
    final ready = ReceivePort();
    addTearDown(ready.close);
    final origin = await Isolate.spawn(_serveClip, ready.sendPort);
    addTearDown(() => origin.kill(priority: Isolate.immediate));
    final port = await ready.first.timeout(const Duration(seconds: 5)) as int;
    final catalog = Catalog.parse(
      await rootBundle.loadString('assets/catalog.json'),
    );
    final dir = await Directory.systemTemp.createTemp('xingyu-native-relay-');
    final library = Library(File.fromUri(dir.uri.resolve('library.json')));
    final relay = _ObservedRelay();
    final player = nativePlayer = Playback(library, catalog, mediaProxy: relay);
    addTearDown(() async {
      await player.close();
      await relay.close();
      player.dispose();
      await library.flush();
      library.dispose();
      await dir.delete(recursive: true);
    });
    await library.load();
    await tester.pumpWidget(
      ListenableBuilder(listenable: player, builder: (_, _) => player.surface),
    );

    Future<void> retired(Uri address) async {
      final client = HttpClient();
      try {
        final request = await client
            .getUrl(address)
            .timeout(const Duration(seconds: 3));
        final response = await request.close().timeout(
          const Duration(seconds: 3),
        );
        expect(response.statusCode, HttpStatus.notFound);
        await response.drain<void>().timeout(const Duration(seconds: 3));
      } finally {
        client.close(force: true);
      }
    }

    final checkpoints = <String, int>{};
    Future<void> watch(String id, int resume) async {
      currentAttempt?.finish(NativeEvidenceOutcome.passed, player: player);
      currentAttempt = evidence.beginAttempt(
        NativeEvidenceScenario.relay,
        parent: currentAttempt,
        action: resume > 0
            ? NativeEvidenceAction.resume
            : currentAttempt == null
            ? NativeEvidenceAction.start
            : NativeEvidenceAction.switchEpisode,
        checkpointSeconds: resume,
      );
      evidence.observe(currentAttempt!, player);
      final episode = Episode.online(id: id, title: id, remoteId: id);
      final timer = Stopwatch()..start();
      final previousGeneration = player.generation;
      await player.select(
        episode,
        plan: MediaPlan(
          episodeId: id,
          url: Uri.parse('http://127.0.0.1:$port/$id.mp4'),
        ),
      );
      final window = evidence.window(
        currentAttempt!,
        NativeEvidenceWindowKind.advance,
      );
      try {
        var snapshot = window.sample(player);
        window.failure = NativeEvidenceFailure.nativeError;
        expect(snapshot.phase, PlaybackEvidencePhase.playing);
        window.failure = NativeEvidenceFailure.generationChanged;
        expect(snapshot.generation, previousGeneration + 1);
        final start = snapshot.positionMs!;
        window.failure = NativeEvidenceFailure.firstReading;
        expect(
          start,
          inInclusiveRange(resume * 1000 - 250, resume * 1000 + 1000),
        );
        final generation = snapshot.generation;
        final backend = snapshot.backend;
        var high = start;
        var advances = 0;
        for (var i = 0; i < 50; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          snapshot = window.sample(player);
          window.failure = NativeEvidenceFailure.episodeChanged;
          expect(player.episode?.id == id, isTrue);
          window.failure = NativeEvidenceFailure.generationChanged;
          expect(snapshot.generation, generation);
          expect(snapshot.backend, backend);
          window.failure = NativeEvidenceFailure.nativeError;
          expect(snapshot.phase == PlaybackEvidencePhase.failed, isFalse);
          final currentMs = snapshot.positionMs!;
          if (currentMs > high) {
            high = currentMs;
            advances++;
          }
          if (advances >= 2 && high >= start + 1000) break;
        }
        window.failure = NativeEvidenceFailure.clockThreshold;
        expect(advances, greaterThanOrEqualTo(2));
        expect(high, greaterThanOrEqualTo(start + 1000));
        expect(timer.elapsed, lessThan(const Duration(seconds: 15)));
        window.markPassed();
      } finally {
        window.finish();
      }
      await player.pause();
      expect(player.phase, 'paused');
      expect(player.saveError, isNull);
      checkpoints[id] = player.position;
      expect(library.progress[id], checkpoints[id]);
      evidence.observe(
        currentAttempt!,
        player,
        action: NativeEvidenceAction.checkpoint,
        checkpointSeconds: checkpoints[id],
      );
      expect(player.waitingNotice, isNull);
      // A released decoder must also retire its loopback route. Exercise the
      // old address without logging its temporary capability token.
      if (relay.routes.length > 1) {
        await retired(relay.routes[relay.routes.length - 2]);
      }
    }

    await watch('relay-first', 0);
    await player.seek(6);
    checkpoints['relay-first'] = 6;
    expect(library.progress['relay-first'], 6);
    await watch('relay-second', 0);
    await player.close();
    await library.load();
    expect(library.progress['relay-first'], 6);
    expect(library.progress['relay-second'], greaterThan(0));
    await watch('relay-first', 6);
    final initialGeneration = player.generation;
    for (var i = 1; i <= 20; i++) {
      // Distinct IDs keep the short fixture away from completion while still
      // exercising the same worker, decoder teardown and progress store.
      await watch('relay-stress-$i', 0);
      expect(player.generation, initialGeneration + i);
    }
    await player.close();
    await retired(relay.routes.last);
    await library.load();
    for (final entry in checkpoints.entries) {
      expect(library.progress[entry.key], entry.value);
    }
    expect(relay.routes.length, 23);
    debugPrint('Native playback relay stress passed');
    await tester.pumpWidget(const SizedBox.shrink());
    passed = true;
  } finally {
    currentAttempt?.finish(
      passed ? NativeEvidenceOutcome.passed : NativeEvidenceOutcome.failed,
      player: nativePlayer,
    );
    evidence.complete(
      outcome: passed
          ? NativeEvidenceOutcome.passed
          : NativeEvidenceOutcome.failed,
      player: nativePlayer,
    );
  }
}
