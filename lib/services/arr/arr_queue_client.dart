import 'dart:convert';

import 'package:http/http.dart' as http;

import '../settings_service.dart';

enum ArrKind { sonarr, radarr }

/// One download in a Sonarr or Radarr queue.
class ArrQueueItem {
  final ArrKind kind;
  final String title;

  /// Sonarr only: "S01E02 - Episode name", or just the season/episode code.
  final String? episode;
  final double progress;
  final String? timeLeft;
  final String status;

  const ArrQueueItem({
    required this.kind,
    required this.title,
    this.episode,
    required this.progress,
    this.timeLeft,
    required this.status,
  });

  int get percent => progress.round().clamp(0, 100);

  /// Queue record from `GET /api/v3/queue?includeSeries=true&includeMovie=true`.
  factory ArrQueueItem.fromJson(ArrKind kind, Map<String, dynamic> json) {
    final series = json['series'] is Map<String, dynamic> ? json['series'] as Map<String, dynamic> : null;
    final movie = json['movie'] is Map<String, dynamic> ? json['movie'] as Map<String, dynamic> : null;
    final episode = json['episode'] is Map<String, dynamic> ? json['episode'] as Map<String, dynamic> : null;
    final size = (json['size'] as num?)?.toDouble() ?? 0;
    final left = (json['sizeleft'] as num?)?.toDouble() ?? 0;
    final named = kind == ArrKind.sonarr ? series : movie;
    final title = named?['title'] ?? json['title'] ?? 'Unknown';
    return ArrQueueItem(
      kind: kind,
      title: title.toString(),
      episode: kind == ArrKind.sonarr ? _episodeLabel(episode) : null,
      progress: size <= 0 ? 0 : ((size - left) / size * 100).clamp(0, 100).toDouble(),
      timeLeft: json['timeleft']?.toString(),
      status: _statusText(json),
    );
  }

  static String? _episodeLabel(Map<String, dynamic>? e) {
    if (e == null) return null;
    final s = (e['seasonNumber'] as num?)?.toInt();
    final n = (e['episodeNumber'] as num?)?.toInt();
    final code = s == null || n == null ? null : 'S${s.toString().padLeft(2, '0')}E${n.toString().padLeft(2, '0')}';
    final name = e['title']?.toString();
    if (code == null) return name;
    return name == null || name.isEmpty ? code : '$code - $name';
  }

  static String _statusText(Map<String, dynamic> json) {
    final tracked = json['trackedDownloadStatus']?.toString();
    final state = json['trackedDownloadState']?.toString();
    final raw = json['status']?.toString() ?? '';
    if (tracked == 'warning' || tracked == 'error') return tracked == 'error' ? 'Error' : 'Warning';
    return switch (state) {
      'importPending' => 'Waiting to import',
      'importing' => 'Importing',
      'importBlocked' => 'Import blocked',
      'failed' || 'failedPending' => 'Failed',
      _ => switch (raw) {
        'downloading' => 'Downloading',
        'queued' => 'Queued',
        'paused' => 'Paused',
        'completed' => 'Completed',
        'delay' => 'Delayed',
        'failed' => 'Failed',
        'warning' => 'Warning',
        '' => 'Unknown',
        _ => raw[0].toUpperCase() + raw.substring(1),
      },
    };
  }
}

/// Read-only client for a Sonarr or Radarr v3 API (`X-Api-Key` header).
class ArrQueueClient {
  final ArrKind kind;
  final String baseUrl;
  final String _apiKey;
  final http.Client _http;

  ArrQueueClient({required this.kind, required String baseUrl, required String apiKey, http.Client? httpClient})
    : baseUrl = _normalize(baseUrl),
      _apiKey = apiKey.trim(),
      _http = httpClient ?? http.Client();

  static String _normalize(String input) {
    var v = input.trim();
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  /// The configured client for [kind], or null when URL or key is empty.
  static ArrQueueClient? fromSettings(ArrKind kind, {http.Client? httpClient}) {
    final s = SettingsService.instance;
    final url = s.read(kind == ArrKind.sonarr ? SettingsService.sonarrUrl : SettingsService.radarrUrl);
    final key = s.read(kind == ArrKind.sonarr ? SettingsService.sonarrApiKey : SettingsService.radarrApiKey);
    if (url.trim().isEmpty || key.trim().isEmpty) return null;
    return ArrQueueClient(kind: kind, baseUrl: url, apiKey: key, httpClient: httpClient);
  }

  static bool isConfigured(ArrKind kind) => fromSettings(kind) != null;

  Future<List<ArrQueueItem>> getQueue() async {
    final include = kind == ArrKind.sonarr ? 'includeSeries=true&includeEpisode=true' : 'includeMovie=true';
    final uri = Uri.parse('$baseUrl/api/v3/queue?pageSize=200&$include');
    final res = await _http
        .get(uri, headers: {'X-Api-Key': _apiKey, 'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw ArrException('The API key was rejected.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ArrException('The server answered ${res.statusCode}.');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes));
    final records = data is Map<String, dynamic> ? data['records'] : data;
    return [
      if (records is List)
        for (final r in records)
          if (r is Map<String, dynamic>) ArrQueueItem.fromJson(kind, r),
    ];
  }

  void dispose() => _http.close();
}

class ArrException implements Exception {
  final String message;
  ArrException(this.message);
  @override
  String toString() => message;
}
