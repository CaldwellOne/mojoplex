import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../utils/app_logger.dart';

/// MojoPlex: league teams and team schedules from ESPN's public site API
/// (a Dart port of Mojo TV's services/espnLeague.ts). Cached for the session;
/// a failed read returns the last good answer or an empty list.

/// A league ESPN lists teams for.
class MojoLeague {
  final String name;
  final String path; // ESPN path, e.g. "football/nfl"

  /// Whether a nickname alone may identify a team ("Bills"). Off where the short name is a city
  /// ("Atlanta" in MLS) or a school shared by many sports.
  final bool nicknames;

  /// College football: only FBS teams (ESPN lists 700+ otherwise).
  final bool fbsOnly;

  const MojoLeague(this.name, this.path, {this.nicknames = true, this.fbsOnly = false});

  String get sport => path.split('/').first;
}

const _nfl = MojoLeague('NFL', 'football/nfl');
const _nba = MojoLeague('NBA', 'basketball/nba');
const _mlb = MojoLeague('MLB', 'baseball/mlb');
const _nhl = MojoLeague('NHL', 'hockey/nhl');
const _wnba = MojoLeague('WNBA', 'basketball/wnba');
const _cfl = MojoLeague('CFL', 'football/cfl');
const _ufl = MojoLeague('UFL', 'football/ufl');
const _cfb = MojoLeague('College Football', 'football/college-football', nicknames: false, fbsOnly: true);
const _cbb = MojoLeague('College Basketball', 'basketball/mens-college-basketball', nicknames: false);
const _wcbb = MojoLeague("Women's College Basketball", 'basketball/womens-college-basketball', nicknames: false);
const _soccer = [
  MojoLeague('Premier League', 'soccer/eng.1'),
  MojoLeague('La Liga', 'soccer/esp.1'),
  MojoLeague('Bundesliga', 'soccer/ger.1'),
  MojoLeague('Serie A', 'soccer/ita.1'),
  MojoLeague('Ligue 1', 'soccer/fra.1'),
  MojoLeague('Champions League', 'soccer/uefa.champions'),
  MojoLeague('MLS', 'soccer/usa.1', nicknames: false),
  MojoLeague('Liga MX', 'soccer/mex.1', nicknames: false),
  MojoLeague('Championship', 'soccer/eng.2'),
  MojoLeague('Eredivisie', 'soccer/ned.1'),
  MojoLeague('Primeira Liga', 'soccer/por.1'),
  MojoLeague('Scottish Premiership', 'soccer/sco.1'),
];

/// The Mojo categories that are one league: they open straight on its teams.
const Map<String, MojoLeague> mojoLeagues = {'NFL': _nfl, 'NBA': _nba, 'MLB': _mlb, 'NHL': _nhl};

/// Categories that open on a choice of leagues (Jim 12/9: European soccer, CFL, the other majors).
const Map<String, List<MojoLeague>> mojoLeagueChoices = {
  'Sports': [_nfl, _nba, _mlb, _nhl, _wnba, _cfl, _ufl, _cfb, _cbb, _wcbb, ..._soccer],
  'Soccer': _soccer,
};

class EspnTeam {
  final String id;
  final String abbr;
  final String name; // "Washington Commanders"
  final String short; // "Commanders"
  final String logo;

  const EspnTeam({required this.id, required this.abbr, required this.name, required this.short, required this.logo});

  /// The name as guides write it: club tags dropped ("AFC Bournemouth" -> "Bournemouth", "Atlanta United FC" ->
  /// "Atlanta United").
  String get matchName {
    final stripped = name.replaceAll(RegExp(r'^\d+\.\s*|\b(A?FC|CF|SC|SV|SSC|AC|AS|OGC|RC|CD|UD|SD|RCD)\b'), ' ');
    final clean = stripped.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length >= 4 ? clean : name;
  }

  /// [matchName] when safe to search for: in leagues without nicknames a one-word leftover is usually a city
  /// ("FC Cincinnati" -> "Cincinnati"), which would match other teams.
  String? usableMatchName(bool nicknames) {
    final m = matchName;
    if (m == name) return null;
    return nicknames || m.contains(' ') ? m : null;
  }
}

class EspnSide {
  final String abbr;
  final String name;
  final String short; // "Bills"
  final String logo;
  final String? score;

  const EspnSide({required this.abbr, required this.name, this.short = '', required this.logo, this.score});
}

class EspnGame {
  final String id;
  final DateTime? start;
  final String state; // pre | in | post
  final String detail; // "3rd 8:42", "TBD"
  final List<String> networks;
  final EspnSide? home;
  final EspnSide? away;

  const EspnGame({
    required this.id,
    required this.start,
    required this.state,
    required this.detail,
    required this.networks,
    this.home,
    this.away,
  });
}

const _base = 'https://site.api.espn.com/apis/site/v2/sports';
final Map<String, List<EspnTeam>> _teamsCache = {};
final Map<String, (DateTime, List<EspnGame>)> _scheduleCache = {};
final Map<String, (DateTime, List<EspnGame>)> _liveCache = {};

Future<dynamic> _getJson(String url) async {
  final response = await http.get(Uri.parse(url), headers: {'Accept': 'application/json'});
  if (response.statusCode != 200) throw Exception('ESPN ${response.statusCode}');
  return jsonDecode(response.body);
}

List<EspnTeam> parseEspnTeams(dynamic json) {
  final teams = <EspnTeam>[];
  final entries =
      (((json?['sports'] as List?)?.firstOrNull?['leagues'] as List?)?.firstOrNull?['teams'] as List?) ?? [];
  for (final entry in entries) {
    final team = entry is Map ? entry['team'] : null;
    if (team is! Map || team['isActive'] == false) continue;
    final logos = team['logos'] as List?;
    teams.add(
      EspnTeam(
        id: '${team['id']}',
        abbr: team['abbreviation'] as String? ?? '',
        name: team['displayName'] as String? ?? team['name'] as String? ?? '',
        short: team['shortDisplayName'] as String? ?? team['name'] as String? ?? '',
        logo: (logos?.firstOrNull as Map?)?['href'] as String? ?? '',
      ),
    );
  }
  teams.sort((a, b) => a.name.compareTo(b.name));
  return teams;
}

/// The team's games that are not over yet, soonest first.
List<EspnGame> parseEspnSchedule(dynamic json) {
  final games = <EspnGame>[];
  for (final event in (json?['events'] as List?) ?? const []) {
    if (event is! Map) continue;
    final comp = ((event['competitions'] as List?)?.firstOrNull as Map?) ?? const {};
    EspnSide? side(String where) {
      for (final c in (comp['competitors'] as List?) ?? const []) {
        if (c is! Map || c['homeAway'] != where) continue;
        final team = (c['team'] as Map?) ?? const {};
        final logos = team['logos'] as List?;
        final score = c['score'];
        return EspnSide(
          abbr: team['abbreviation'] as String? ?? '',
          name: team['displayName'] as String? ?? '',
          short: team['shortDisplayName'] as String? ?? '',
          logo: (logos?.firstOrNull as Map?)?['href'] as String? ?? team['logo'] as String? ?? '',
          score: score is Map ? score['displayValue'] as String? : score?.toString(),
        );
      }
      return null;
    }

    final status = ((comp['status'] as Map?)?['type'] as Map?) ?? const {};
    final networks = <String>[
      for (final b in (comp['broadcasts'] as List?) ?? const [])
        if (b is Map)
          if (((b['media'] as Map?)?['shortName'] ?? (b['names'] as List?)?.firstOrNull) case final String n) n,
    ];
    games.add(
      EspnGame(
        id: '${event['id']}',
        start: DateTime.tryParse(event['date'] as String? ?? '')?.toLocal(),
        state: status['state'] as String? ?? 'pre',
        detail: status['shortDetail'] as String? ?? '',
        networks: networks,
        home: side('home'),
        away: side('away'),
      ),
    );
  }
  final upcoming = games.where((g) => g.state != 'post').toList()
    ..sort((a, b) => (a.start ?? DateTime(9999)).compareTo(b.start ?? DateTime(9999)));
  return upcoming;
}

Future<List<EspnTeam>> fetchLeagueTeams(MojoLeague league) async {
  final cached = _teamsCache[league.path];
  if (cached != null) return cached;
  try {
    var teams = parseEspnTeams(await _getJson('$_base/${league.path}/teams?limit=1000'));
    if (league.fbsOnly) {
      final fbs = await _fbsTeamIds();
      if (fbs.isNotEmpty) teams = teams.where((t) => fbs.contains(t.id)).toList();
    }
    if (teams.isNotEmpty) _teamsCache[league.path] = teams;
    return teams;
  } catch (e) {
    appLogger.w('ESPN teams failed for ${league.path}', error: e);
    return const [];
  }
}

/// FBS team ids for the current college football season (ESPN core API).
Future<Set<String>> _fbsTeamIds() async {
  final now = DateTime.now();
  final season = now.month >= 7 ? now.year : now.year - 1;
  try {
    final json = await _getJson(
      'https://sports.core.api.espn.com/v2/sports/football/leagues/college-football/seasons/$season/types/2/groups/80/teams?limit=300',
    );
    final ids = <String>{};
    for (final item in (json?['items'] as List?) ?? const []) {
      final ref = item is Map ? item[r'$ref'] as String? : null;
      final match = ref == null ? null : RegExp(r'/teams/(\d+)').firstMatch(ref);
      if (match != null) ids.add(match.group(1)!);
    }
    return ids;
  } catch (e) {
    appLogger.w('ESPN FBS list failed', error: e);
    return const {};
  }
}

/// Refreshed after 5 minutes.
Future<List<EspnGame>> fetchTeamSchedule(String league, String teamId) async {
  final key = '$league/$teamId';
  final cached = _scheduleCache[key];
  if (cached != null && DateTime.now().difference(cached.$1) < const Duration(minutes: 5)) return cached.$2;
  try {
    final games = parseEspnSchedule(await _getJson('$_base/$league/teams/$teamId/schedule'));
    _scheduleCache[key] = (DateTime.now(), games);
    return games;
  } catch (e) {
    appLogger.w('ESPN schedule failed for $key', error: e);
    return cached?.$2 ?? const [];
  }
}

/// The league's games in progress right now (ESPN scoreboard), refreshed after a minute.
Future<List<EspnGame>> fetchLiveGames(String league) async {
  final cached = _liveCache[league];
  if (cached != null && DateTime.now().difference(cached.$1) < const Duration(minutes: 1)) return cached.$2;
  try {
    final games = parseEspnSchedule(await _getJson('$_base/$league/scoreboard')).where((g) => g.state == 'in').toList();
    _liveCache[league] = (DateTime.now(), games);
    return games;
  } catch (e) {
    appLogger.w('ESPN scoreboard failed for $league', error: e);
    return cached?.$2 ?? const [];
  }
}

final RegExp _gameSlotWords = RegExp(r'\b(at|vs\.?|@)\b', caseSensitive: false);

/// Whether a channel title is [team]'s own channel: it names the full team
/// ("NFL Arizona Cardinals"), or the nickname as a whole word when it is not a
/// game listing ("Bills at Jets").
bool channelIsForTeam(String title, EspnTeam team, {bool nicknames = true}) {
  final lower = title.toLowerCase();
  if (team.name.isNotEmpty && lower.contains(team.name.toLowerCase())) return true;
  if (team.usableMatchName(nicknames) case final m? when lower.contains(m.toLowerCase())) return true;
  if (!nicknames) return false;
  final nick = team.short.trim();
  if (nick.isEmpty) return false;
  final word = RegExp('\\b${RegExp.escape(nick)}\\b', caseSensitive: false);
  return word.hasMatch(title) && !_gameSlotWords.hasMatch(title);
}

/// The categories whose channels carry games (a nickname match only counts there).
const Set<String> mojoSportsCategories = {'Sports', 'NFL', 'NBA', 'MLB', 'NHL', 'Soccer', 'Sports News', 'Game Slots'};

final RegExp _placeholder = RegExp(
  r'^\s*(no (event|game|programming|program)|off ?air|to be announced|tba|tbd|stand ?by|coming up|upcoming)',
  caseSensitive: false,
);

/// A guide entry names the whole team ("Buffalo Bills at New York Jets").
bool programNamesTeamFully(String text, EspnTeam team, {bool nicknames = true}) {
  if (_placeholder.hasMatch(text) || team.name.isEmpty) return false;
  final lower = text.toLowerCase();
  if (lower.contains(team.name.toLowerCase())) return true;
  final m = team.usableMatchName(nicknames);
  return m != null && lower.contains(m.toLowerCase());
}

/// A guide entry names the nickname as a whole word ("Bills at Jets").
bool programNamesTeamNickname(String text, EspnTeam team) {
  final nick = team.short.trim();
  if (nick.isEmpty || _placeholder.hasMatch(text)) return false;
  return RegExp('\\b${RegExp.escape(nick)}\\b', caseSensitive: false).hasMatch(text);
}
