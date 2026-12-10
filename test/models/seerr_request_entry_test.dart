import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/seerr/seerr_request.dart';
import 'package:plezy/models/seerr/seerr_request_entry.dart';

Map<String, dynamic> _row(int status, {int? mediaStatus, Map<String, dynamic>? user}) => {
  'id': 9,
  'status': status,
  'is4k': false,
  'createdAt': '2026-12-01T10:00:00.000Z',
  'media': {'mediaType': 'tv', 'tmdbId': 1396, 'status': mediaStatus},
  'requestedBy': user ?? {'displayName': 'Alice'},
};

void main() {
  test('parses a request row', () {
    final e = SeerrRequestEntry.fromJson(_row(1));
    expect(e.id, 9);
    expect(e.mediaType, 'tv');
    expect(e.isMovie, isFalse);
    expect(e.tmdbId, 1396);
    expect(e.requestedBy, 'Alice');
    expect(e.status, SeerrRequestStatus.pending);
    expect(e.createdAt, isNotNull);
  });

  test('status labels', () {
    String label(int s, [int? m]) => SeerrRequestEntry.fromJson(_row(s, mediaStatus: m)).statusLabel;
    expect(label(1), 'Pending');
    expect(label(3), 'Declined');
    expect(label(4), 'Failed');
    expect(label(5), 'Available');
    expect(label(2), 'Approved');
    expect(label(2, 3), 'Processing');
    expect(label(2, 4), 'Partly available');
    expect(label(2, 5), 'Available');
  });

  test('user name falls back and tolerates missing parts', () {
    expect(SeerrRequestEntry.fromJson(_row(1, user: {'plexUsername': 'bob'})).requestedBy, 'bob');
    final bare = SeerrRequestEntry.fromJson({'id': 1, 'status': 2});
    expect(bare.requestedBy, isNull);
    expect(bare.mediaType, 'movie');
    expect(bare.tmdbId, isNull);
  });
}
