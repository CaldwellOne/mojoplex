import '../../models/seerr/seerr_media.dart';
import '../settings_service.dart';

/// MojoPlex: what the user wants left out of Seerr's suggestion shelves
/// (Popular, Trending, Upcoming, "More like this"). Search is never filtered.
class SeerrFilters {
  /// Only titles originally made in English.
  final bool englishOnly;

  /// Minimum TMDB rating (0 = off). Ratings with too few votes to mean
  /// anything are treated as unrated.
  final int minRating;

  /// Only titles released within this many years (0 = off).
  final int maxAgeYears;

  const SeerrFilters({this.englishOnly = false, this.minRating = 0, this.maxAgeYears = 0});

  static const int minVotesForRating = 25;

  static SeerrFilters current() {
    // Not yet initialised (early start-up, unit tests): filter nothing.
    final svc = SettingsService.instanceOrNull;
    if (svc == null) return const SeerrFilters();
    return SeerrFilters(
      englishOnly: svc.read(SettingsService.seerrEnglishOnly),
      minRating: svc.read(SettingsService.seerrMinRating),
      maxAgeYears: svc.read(SettingsService.seerrMaxAgeYears),
    );
  }

  bool get isOff => !englishOnly && minRating <= 0 && maxAgeYears <= 0;

  /// Server-side filters for `/discover/movies` and `/discover/tv` (Seerr
  /// maps `language` to TMDB's original language), so those shelves stay full.
  Map<String, Object?> discoverQuery({required bool tv, DateTime? now}) {
    final today = now ?? DateTime.now();
    return {
      if (englishOnly) 'language': 'en',
      if (minRating > 0) 'voteAverageGte': minRating,
      if (minRating > 0) 'voteCountGte': minVotesForRating,
      if (maxAgeYears > 0) (tv ? 'firstAirDateGte' : 'primaryReleaseDateGte'): _cutoff(today),
    };
  }

  String _cutoff(DateTime today) {
    final d = DateTime(today.year - maxAgeYears, today.month, today.day);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// Whether [media] passes. [unreleased] shelves (Upcoming) skip the rating
  /// check, since nothing there has been rated yet.
  bool keeps(SeerrMedia media, {bool unreleased = false, DateTime? now}) {
    if (englishOnly) {
      final lang = media.originalLanguage;
      if (lang != null && lang.isNotEmpty && lang != 'en') return false;
    }
    if (minRating > 0 && !unreleased) {
      final votes = media.voteCount ?? 0;
      final rating = media.voteAverage ?? 0;
      if (votes < minVotesForRating || rating < minRating) return false;
    }
    if (maxAgeYears > 0) {
      final date = DateTime.tryParse(media.releaseDate ?? media.firstAirDate ?? '');
      if (date != null && date.isBefore(DateTime.parse(_cutoff(now ?? DateTime.now())))) return false;
    }
    return true;
  }
}
