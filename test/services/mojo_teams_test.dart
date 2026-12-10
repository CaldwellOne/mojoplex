import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/services/mojo/espn_league.dart';
import 'package:plezy/services/mojo/mojo_category_layout.dart';
import 'package:plezy/services/mojo/mojo_channel_dedupe.dart';
import 'package:plezy/services/mojo/mojo_picks.dart';
import 'package:plezy/screens/livetv/mojo_guide_search.dart';

LiveTvChannel _ch(String key, String title, String number, {String? server, String? thumb}) =>
    LiveTvChannel(key: key, title: title, number: number, thumb: thumb, hd: false).copyWith(serverId: server);

void main() {
  const bills = EspnTeam(id: '2', abbr: 'BUF', name: 'Buffalo Bills', short: 'Bills', logo: '');

  test('team channel matching', () {
    expect(channelIsForTeam('NFL Buffalo Bills', bills), isTrue);
    expect(channelIsForTeam('Bills TV', bills), isTrue);
    expect(channelIsForTeam('NFL 03: Bills at Jets', bills), isFalse);
    expect(channelIsForTeam('NFL Network', bills), isFalse);
  });

  test('one copy per channel, Jellyfin first unless only Plex has a logo', () {
    final list = dedupeMojoChannels([
      _ch('1', 'NFL Buffalo Bills', '913', server: 'plex', thumb: '/p.png'),
      _ch('2', 'NFL Buffalo Bills', '913', server: 'jf', thumb: '/j.png'),
      _ch('3', 'NFL Network', '212', server: 'plex', thumb: '/p.png'),
      _ch('4', 'NFL Network', '212', server: 'jf'),
      _ch('5', 'NFL RedZone', '213', server: 'jf'),
    ], (c) => c.serverId == 'jf');
    expect(list.map((c) => c.key), ['2', '3', '5']);
  });

  test('schedule keeps games not over, soonest first', () {
    final games = parseEspnSchedule({
      'events': [
        {
          'id': 'b',
          'date': '2027-01-10T18:00Z',
          'competitions': [
            {
              'status': {
                'type': {'state': 'pre', 'shortDetail': '1/10 - 1:00 PM EST'},
              },
              'broadcasts': [
                {
                  'media': {'shortName': 'CBS'},
                },
              ],
              'competitors': [
                {
                  'homeAway': 'home',
                  'team': {'abbreviation': 'BUF', 'displayName': 'Buffalo Bills'},
                },
                {
                  'homeAway': 'away',
                  'team': {'abbreviation': 'NYJ', 'displayName': 'New York Jets'},
                },
              ],
            },
          ],
        },
        {
          'id': 'a',
          'date': '2026-12-01T18:00Z',
          'competitions': [
            {
              'status': {
                'type': {'state': 'post'},
              },
            },
          ],
        },
      ],
    });
    expect(games.map((g) => g.id), ['b']);
    expect(games.single.networks, ['CBS']);
    expect(games.single.away?.name, 'New York Jets');
  });

  test('guide entries about a team', () {
    expect(programNamesTeamFully('Buffalo Bills at New York Jets', bills), isTrue);
    expect(programNamesTeamNickname('NFL Football: Bills at Jets', bills), isTrue);
    expect(programNamesTeamNickname('No Event: Bills', bills), isFalse);
    expect(programNamesTeamNickname('Billsville Tonight', bills), isFalse);
  });

  test('category layout: favorites first, then order, hidden dropped', () {
    const names = ['Sports', 'Local Stations', 'News', 'NFL', 'NBA'];
    final out = applyMojoCategoryLayout(
      names,
      (n) => n,
      order: ['News', 'Sports'],
      hidden: {'NBA'},
      favorites: {'NFL'},
    );
    expect(out, ['NFL', 'News', 'Sports', 'Local Stations']);
    expect(applyMojoCategoryLayout(names, (n) => n, hidden: {'NBA'}, includeHidden: true).length, 5);
  });

  test('club names as guides write them', () {
    const bournemouth = EspnTeam(id: '1', abbr: 'BOU', name: 'AFC Bournemouth', short: 'Bournemouth', logo: '');
    const cincy = EspnTeam(id: '2', abbr: 'CIN', name: 'FC Cincinnati', short: 'Cincinnati', logo: '');
    const atl = EspnTeam(id: '3', abbr: 'ATL', name: 'Atlanta United FC', short: 'Atlanta', logo: '');
    expect(programNamesTeamFully('Bournemouth vs. Arsenal', bournemouth), isTrue);
    expect(programNamesTeamFully('Atlanta United vs. Inter Miami', atl, nicknames: false), isTrue);
    expect(programNamesTeamFully('Steelers at Cincinnati Bengals', cincy, nicknames: false), isFalse);
    expect(channelIsForTeam('Atlanta Hawks', atl, nicknames: false), isFalse);
  });

  test('starred first, hidden left out unless shown', () {
    const items = ['a', 'b', 'c', 'd'];
    expect(arrangeMojoPicks(items, (s) => s, favorites: {'c'}, hidden: {'b'}), ['c', 'a', 'd']);
    expect(arrangeMojoPicks(items, (s) => s, favorites: {'c'}, hidden: {'b'}, showHidden: true), ['c', 'a', 'b', 'd']);
  });

  test('guide entries about one game', () {
    const game = EspnGame(
      id: 'g',
      start: null,
      state: 'in',
      detail: '',
      networks: [],
      home: EspnSide(abbr: 'NYJ', name: 'New York Jets', short: 'Jets', logo: ''),
      away: EspnSide(abbr: 'BUF', name: 'Buffalo Bills', short: 'Bills', logo: ''),
    );
    const nfl = MojoLeague('NFL', 'football/nfl');
    final match = mojoGameMatcher(game, nfl);
    expect(match('Buffalo Bills at New York Jets').full, isTrue);
    expect(match('NFL Football: Bills at Jets').nickname, isTrue);
    expect(match('Bills Postgame').nickname, isFalse);
    expect(match('No Event: Bills at Jets').nickname, isFalse);
  });
}
