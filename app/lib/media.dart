import 'package:flutter/foundation.dart';

/// A playable media candidate attached to one stable episode identity.
/// The candidate is metadata only. The bytes are always fetched by the player.
class MediaCandidate {
  const MediaCandidate({
    required this.id,
    required this.url,
    this.quality = 0,
    this.lineId = 'default',
    this.headers = const {},
    this.subtitleUrls = const [],
    this.expiresAt,
  });

  final String id;
  final Uri url;
  final int quality;
  final String lineId;
  final Map<String, String> headers;
  final List<Uri> subtitleUrls;
  final DateTime? expiresAt;

  bool get expired => expiresAt != null && !expiresAt!.isAfter(DateTime.now());

  Map<String, Object?> toJson() => {
    'id': id,
    'url': url.toString(),
    'quality': quality,
    'lineId': lineId,
    'headers': headers,
    'subtitles': [for (final item in subtitleUrls) item.toString()],
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
  };

  factory MediaCandidate.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final rawUrl = json['url'];
    if (id is! String || id.trim().isEmpty || rawUrl is! String) {
      throw const FormatException('媒体候选缺少标识或地址');
    }
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.isAbsolute) {
      throw const FormatException('媒体地址无效');
    }
    final rawHeaders = json['headers'];
    final rawSubtitles = json['subtitles'];
    Uri? parseSubtitle(Object? value) {
      if (value is! String) return null;
      final candidate = Uri.tryParse(value);
      return candidate?.isAbsolute == true ? candidate : null;
    }

    return MediaCandidate(
      id: id,
      url: uri,
      quality: json['quality'] is num ? (json['quality'] as num).toInt() : 0,
      lineId: json['lineId'] is String && (json['lineId'] as String).isNotEmpty
          ? json['lineId'] as String
          : 'default',
      headers: rawHeaders is Map
          ? {
              for (final entry in rawHeaders.entries)
                entry.key.toString(): entry.value.toString(),
            }
          : const {},
      subtitleUrls: rawSubtitles is List
          ? [for (final item in rawSubtitles) ?parseSubtitle(item)]
          : const [],
      expiresAt: json['expiresAt'] is String
          ? DateTime.tryParse(json['expiresAt'] as String)
          : null,
    );
  }
}

class MediaPlan {
  const MediaPlan({
    required this.episodeId,
    required this.url,
    this.headers = const {},
    this.quality = 0,
    this.lineId = 'default',
    this.subtitleUrls = const [],
    this.local = false,
  });

  final String episodeId;
  final Uri url;
  final Map<String, String> headers;
  final int quality;
  final String lineId;
  final List<Uri> subtitleUrls;
  final bool local;

  Map<String, Object?> toJson() => {
    'episodeId': episodeId,
    'url': url.toString(),
    'headers': headers,
    'quality': quality,
    'lineId': lineId,
    'subtitles': [for (final item in subtitleUrls) item.toString()],
    'local': local,
  };

  factory MediaPlan.fromJson(Map<String, Object?> json) {
    final episodeId = json['episodeId'];
    final rawUrl = json['url'];
    if (episodeId is! String || episodeId.isEmpty || rawUrl is! String) {
      throw const FormatException('媒体计划缺少剧集或地址');
    }
    final url = Uri.tryParse(rawUrl);
    if (url == null || !url.isAbsolute) {
      throw const FormatException('媒体地址无效');
    }
    final headers = json['headers'] is Map
        ? {
            for (final entry in (json['headers'] as Map).entries)
              entry.key.toString(): entry.value.toString(),
          }
        : const <String, String>{};
    Uri? parseSubtitle(Object? value) {
      if (value is! String) return null;
      final candidate = Uri.tryParse(value);
      return candidate?.isAbsolute == true ? candidate : null;
    }

    final subtitles = json['subtitles'] is List
        ? [for (final item in json['subtitles'] as List) ?parseSubtitle(item)]
        : const <Uri>[];
    return MediaPlan(
      episodeId: episodeId,
      url: url,
      headers: headers,
      quality: json['quality'] is num ? (json['quality'] as num).toInt() : 0,
      lineId: json['lineId'] as String? ?? 'default',
      subtitleUrls: subtitles,
      local: json['local'] == true,
    );
  }
}

class MediaResolutionFailure implements Exception {
  const MediaResolutionFailure(this.message, {this.retryable = true});

  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

@immutable
class PlayLine {
  const PlayLine({
    required this.id,
    required this.label,
    this.candidates = const [],
  });

  final String id;
  final String label;
  final List<MediaCandidate> candidates;
}

@immutable
class DramaSeason {
  const DramaSeason({
    required this.id,
    required this.label,
    this.upcoming = false,
    this.episodes = const [],
  });

  final String id;
  final String label;
  final bool upcoming;
  final List<EpisodeLike> episodes;
}

abstract interface class MediaResolver {
  Future<MediaPlan> resolve(
    EpisodeLike episode, {
    String? lineId,
    int? quality,
  });
}

/// Minimal structural contract used by adapters without importing Catalog.
abstract interface class EpisodeLike {
  String get id;
  String get asset;
  String get sourceId;
  List<MediaCandidate> get mediaCandidates;
}

MediaCandidate? chooseMediaCandidate(
  Iterable<MediaCandidate> candidates, {
  String? lineId,
  int? quality,
}) {
  final available = [
    for (final candidate in candidates)
      if (!candidate.expired && (lineId == null || candidate.lineId == lineId))
        candidate,
  ];
  if (available.isEmpty) return null;
  available.sort((a, b) {
    final qualityOrder = (quality == null)
        ? b.quality.compareTo(a.quality)
        : (a.quality - quality).abs().compareTo((b.quality - quality).abs());
    return qualityOrder == 0 ? a.id.compareTo(b.id) : qualityOrder;
  });
  return available.first;
}
