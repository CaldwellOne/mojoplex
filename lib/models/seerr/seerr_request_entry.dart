import 'seerr_request.dart';

/// MojoPlex: one row of `GET /request` for the Requests screen.
///
/// Hand-parsed (no codegen): the list carries ids and statuses only. The
/// title and poster come from a second lookup by [tmdbId].
class SeerrRequestEntry {
  final int id;
  final SeerrRequestStatus status;
  final String mediaType;
  final int? tmdbId;

  /// Raw `MediaInfo.status` code (3 processing, 4 partial, 5 available).
  final int? mediaStatusCode;
  final bool is4k;
  final String? requestedBy;
  final DateTime? createdAt;

  const SeerrRequestEntry({
    required this.id,
    required this.status,
    required this.mediaType,
    this.tmdbId,
    this.mediaStatusCode,
    this.is4k = false,
    this.requestedBy,
    this.createdAt,
  });

  bool get isMovie => mediaType == 'movie';

  /// Short status for the list: Pending, Approved, Processing, Available,
  /// Partly available, Declined or Failed.
  String get statusLabel {
    switch (status) {
      case SeerrRequestStatus.pending:
        return 'Pending';
      case SeerrRequestStatus.declined:
        return 'Declined';
      case SeerrRequestStatus.failed:
        return 'Failed';
      case SeerrRequestStatus.completed:
        return 'Available';
      case SeerrRequestStatus.approved:
        return switch (mediaStatusCode) {
          5 => 'Available',
          4 => 'Partly available',
          3 => 'Processing',
          _ => 'Approved',
        };
    }
  }

  factory SeerrRequestEntry.fromJson(Map<String, dynamic> json) {
    final media = json['media'] is Map<String, dynamic> ? json['media'] as Map<String, dynamic> : const {};
    final user = json['requestedBy'] is Map<String, dynamic> ? json['requestedBy'] as Map<String, dynamic> : const {};
    final name = _firstText([
      user['displayName'],
      user['username'],
      user['plexUsername'],
      user['jellyfinUsername'],
      user['email'],
    ]);
    final is4k = json['is4k'] == true;
    return SeerrRequestEntry(
      id: (json['id'] as num).toInt(),
      status: SeerrRequestStatus.fromCode((json['status'] as num?)?.toInt()),
      mediaType: (media['mediaType'] ?? json['type'] ?? 'movie').toString(),
      tmdbId: (media['tmdbId'] as num?)?.toInt(),
      mediaStatusCode: ((is4k ? media['status4k'] : media['status']) as num?)?.toInt(),
      is4k: is4k,
      requestedBy: name,
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()),
    );
  }

  static String? _firstText(List<Object?> values) {
    for (final v in values) {
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }
}

/// Title, year and poster for a request, from Seerr's movie/tv lookup.
class SeerrRequestTitle {
  final String title;
  final int? year;
  final String? posterPath;

  const SeerrRequestTitle({required this.title, this.year, this.posterPath});
}
