import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/seerr/seerr_media.dart';
import 'package:plezy/services/seerr/seerr_filters.dart';

SeerrMedia _m({String lang = 'en', double rating = 7, int votes = 500, String date = '2024-05-01'}) => SeerrMedia(
  id: 1,
  mediaType: 'movie',
  originalLanguage: lang,
  voteAverage: rating,
  voteCount: votes,
  releaseDate: date,
);

void main() {
  final now = DateTime(2026, 12, 9);
  const f = SeerrFilters(englishOnly: true, minRating: 6, maxAgeYears: 10);

  test('off keeps everything', () {
    expect(const SeerrFilters().isOff, isTrue);
    expect(
      const SeerrFilters().keeps(
        _m(lang: 'tr', rating: 2, date: '1950-01-01'),
        now: now,
      ),
      isTrue,
    );
  });

  test('drops foreign, low rated, few votes, and old', () {
    expect(f.keeps(_m(), now: now), isTrue);
    expect(f.keeps(_m(lang: 'tr'), now: now), isFalse);
    expect(f.keeps(_m(rating: 5.9), now: now), isFalse);
    expect(f.keeps(_m(rating: 7.4, votes: 5), now: now), isFalse);
    expect(f.keeps(_m(date: '2010-01-01'), now: now), isFalse);
  });

  test('upcoming skips the rating check', () {
    expect(f.keeps(_m(rating: 0, votes: 0, date: '2027-03-01'), unreleased: true, now: now), isTrue);
  });

  test('discover query carries server-side filters', () {
    final q = f.discoverQuery(tv: true, now: now);
    expect(q['language'], 'en');
    expect(q['voteAverageGte'], 6);
    expect(q['firstAirDateGte'], '2016-12-09');
    expect(f.discoverQuery(tv: false, now: now).containsKey('primaryReleaseDateGte'), isTrue);
  });
}
