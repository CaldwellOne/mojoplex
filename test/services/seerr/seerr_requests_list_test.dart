import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/models/seerr/seerr_request.dart';
import 'package:plezy/models/seerr/seerr_request_entry.dart';
import 'package:plezy/models/seerr/seerr_session.dart';
import 'package:plezy/services/seerr/seerr_client.dart';

SeerrSession _session() => const SeerrSession(
  baseUrl: 'https://seerr.example.com',
  method: SeerrAuthMethod.jellyfin,
  identifier: 'alice',
  secret: 'hunter2',
  cookie: 'cookie',
  userId: 7,
  permissions: 2,
  displayName: 'Alice',
  instanceLabel: 'Seerr',
  createdAt: 0,
);

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

SeerrClient _client(MockClient mock) => SeerrClient(_session(), onSessionInvalidated: () {}, httpClient: mock);

void main() {
  test('getRequests asks newest first and parses rows and paging', () async {
    late http.Request seen;
    final client = _client(
      MockClient((r) async {
        seen = r;
        return _json({
          'pageInfo': {'pages': 3, 'pageSize': 2, 'results': 5, 'page': 1},
          'results': [
            {
              'id': 2,
              'status': 1,
              'media': {'mediaType': 'movie', 'tmdbId': 11},
              'requestedBy': {'displayName': 'Bob'},
            },
            {
              'id': 1,
              'status': 2,
              'media': {'mediaType': 'tv', 'tmdbId': 22, 'status': 3},
              'requestedBy': {'displayName': 'Cy'},
            },
          ],
        });
      }),
    );
    final page = await client.getRequests(take: 2, skip: 0);
    expect(seen.method, 'GET');
    expect(seen.url.path, '/api/v1/request');
    expect(seen.url.queryParameters['sort'], 'added');
    expect(seen.url.queryParameters['take'], '2');
    expect(page.items.map((e) => e.id), [2, 1]);
    expect(page.items.last.statusLabel, 'Processing');
    expect(page.hasMore, isTrue);
    expect(page.totalResults, 5);
  });

  test('approve and decline POST to the right routes', () async {
    final calls = <String>[];
    final client = _client(
      MockClient((r) async {
        calls.add('${r.method} ${r.url.path}');
        return _json({'id': 5, 'status': 2});
      }),
    );
    await client.approveRequest(5);
    await client.declineRequest(6);
    expect(calls, ['POST /api/v1/request/5/approve', 'POST /api/v1/request/6/decline']);
  });

  test('getRequestTitle reads the movie lookup', () async {
    final client = _client(
      MockClient((r) async {
        expect(r.url.path, '/api/v1/movie/11');
        return _json({'id': 11, 'title': 'Big Movie', 'releaseDate': '2020-05-01', 'posterPath': '/p.jpg'});
      }),
    );
    const entry = SeerrRequestEntry(id: 1, status: SeerrRequestStatus.pending, mediaType: 'movie', tmdbId: 11);
    final t = await client.getRequestTitle(entry);
    expect(t.title, 'Big Movie');
    expect(t.year, 2020);
    expect(t.posterPath, '/p.jpg');
  });
}
