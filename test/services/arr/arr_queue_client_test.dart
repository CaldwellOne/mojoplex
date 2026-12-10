import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/screens/downloads_queue_screen.dart';
import 'package:plezy/services/arr/arr_queue_client.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  test('sonarr queue parses episode, progress, time left and status; sends key', () async {
    late http.Request seen;
    final client = ArrQueueClient(
      kind: ArrKind.sonarr,
      baseUrl: 'http://sonarr.test:8989/',
      apiKey: ' secret ',
      httpClient: MockClient((r) async {
        seen = r;
        return _json({
          'records': [
            {
              'title': 'Show.S01E02.1080p',
              'series': {'title': 'Show'},
              'episode': {'seasonNumber': 1, 'episodeNumber': 2, 'title': 'Pilot'},
              'size': 1000,
              'sizeleft': 250,
              'timeleft': '00:12:30',
              'status': 'downloading',
              'trackedDownloadStatus': 'ok',
              'trackedDownloadState': 'downloading',
            },
          ],
        });
      }),
    );
    final items = await client.getQueue();
    expect(seen.url.path, '/api/v3/queue');
    expect(seen.url.queryParameters['includeSeries'], 'true');
    expect(seen.headers['X-Api-Key'], 'secret');
    expect(items, hasLength(1));
    expect(items.single.title, 'Show');
    expect(items.single.episode, 'S01E02 - Pilot');
    expect(items.single.percent, 75);
    expect(items.single.status, 'Downloading');
    expect(describeQueueItem(items.single), 'S01E02 - Pilot  |  75%  |  00:12:30 left  |  Downloading');
  });

  test('radarr queue uses the movie title and asks for movies', () async {
    late http.Request seen;
    final client = ArrQueueClient(
      kind: ArrKind.radarr,
      baseUrl: 'http://radarr.test',
      apiKey: 'k',
      httpClient: MockClient((r) async {
        seen = r;
        return _json({
          'records': [
            {
              'title': 'x',
              'movie': {'title': 'Big Movie'},
              'size': 0,
              'sizeleft': 0,
              'status': 'queued',
            },
            {
              'title': 'y',
              'movie': {'title': 'Warned'},
              'size': 10,
              'sizeleft': 5,
              'trackedDownloadStatus': 'warning',
            },
          ],
        });
      }),
    );
    final items = await client.getQueue();
    expect(seen.url.queryParameters['includeMovie'], 'true');
    expect(items.map((e) => e.title), ['Big Movie', 'Warned']);
    expect(items.first.percent, 0);
    expect(items.first.status, 'Queued');
    expect(items.last.status, 'Warning');
    expect(items.first.episode, isNull);
  });

  test('a rejected key and a server error give plain messages', () async {
    ArrQueueClient make(int code) => ArrQueueClient(
      kind: ArrKind.radarr,
      baseUrl: 'http://r',
      apiKey: 'k',
      httpClient: MockClient((_) async => _json({}, code)),
    );
    expect(make(401).getQueue(), throwsA(isA<ArrException>().having((e) => e.toString(), 'msg', contains('rejected'))));
    expect(make(500).getQueue(), throwsA(isA<ArrException>().having((e) => e.toString(), 'msg', contains('500'))));
  });
}
