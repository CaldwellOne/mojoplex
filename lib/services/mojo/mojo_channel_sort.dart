// MojoPlex: sorts any server's live TV channels into the Home category groups by itself.
// A Dart port of Mojo TV's services/mojoAutoSort.ts (Jim 11/30: "a search can just do that for them").
// Signals, strongest first: the channel's name, the playlist group-titles it sits in, and, only for a channel
// nothing else placed, the guide labels the server puts on what it airs. A channel nothing places goes to Other.
// Pure: no fetching, so it is tested on its own (test/services/mojo_channel_sort_test.dart).

const String otherGroup = 'Other';
const String localStationsGroup = 'Local Stations';

enum AiringLabel { sports, news, kids, movie }

class SortableChannel {
  final String id;
  final String name;
  const SortableChannel(this.id, this.name);
}

class ChannelGroup {
  final String name;
  final List<String> channelIds;
  const ChannelGroup(this.name, this.channelIds);
}

class SortResult {
  final Map<String, List<String>> groups;
  final List<String> other;
  const SortResult(this.groups, this.other);
}

class _Rule {
  final String group;
  final RegExp? name;
  final RegExp? title;
  const _Rule(this.group, {this.name, this.title});
}

RegExp _i(String source) => RegExp(source, caseSensitive: false);

final RegExp _sportsNews = _i(
  r"^(ESPN|ESPN ?2|ESPNews|ESPNU|FS1|FS2|Fox Sports [12]|CBS Sports Network|CBSSN|NFL Network|MLB Network|NBA TV|NHL Network|Golf Channel|Tennis Channel|beIN Sports.*|SEC Network|ACC Network|Big Ten Network|BTN|Stadium|Sky Sports.*|TSN ?\d*|Sportsnet.*|SPORTSNET ONE.*)$",
);
final RegExp _nationalNews = _i(
  r"\b(CNN|CNN Headline|HLN|Fox News|Fox Business|MSNBC|MS NOW|CNBC|NewsNation|Newsmax|ABC News|CBS News|NBC News|C-SPAN\d?|Bloomberg|AccuWeather|Cheddar|Live Now|Spectrum News?|TYT|Yahoo Finance|CBN News|Scripps News|Weather Channel|Fox Weather|Weather Nation|Court ?TV)\b",
);
final RegExp _worldNews = _i(
  r"\b(BBC|Sky News|Al Jazeera|France ?24|DW|Deutsche Welle|CNN International|Euronews|NHK|CGTN|i24|TRT|WION|ABC Australia|CBC News|CTV News|Global News|RT News)\b",
);
final RegExp _sportsName = _i(
  r"\b(ESPN\w*|FS[12]|Fox Sports|Sports?|Sportsnet|TSN|beIN|DAZN|NFL|NBA|WNBA|MLB|NHL|MLS|NCAA|SEC Network|ACC Network|Big Ten|BTN|Pac-?12|Golf|Tennis|Racing|NASCAR|F1|Formula|UFC|WWE|Boxing|Fight|Stadium|Bally|Altitude|MSG|NESN|YES Network|SNY|Marquee|Monumental|Root Sports|Spectrum Sportsnet|Outdoor Channel|Sportsman|Willow|MASN|MSGSN\d?|FanDuel|VSiN|PGA Tour|Billiard|BKFC|Cowboy Channel|Pickleball|Racer|Red Bull TV|World Fishing|ACC Digital|Motor ?Trend|Eurosport|Premier League|Soccer|Futbol|Fútbol|TUDN|Deportes|Olympic)\b",
);
final RegExp _soccer = _i(
  r"\b(Soccer|Futbol|Fútbol|Premier League|EPL|La ?Liga|Bundesliga|Serie A|Ligue 1|MLS|UEFA|FIFA|Champions League|beIN|TUDN|Univision Deportes|Fox Deportes|GolTV|Gol TV|ESPN Deportes|Fubo Sports)\b",
);
final RegExp _gameSlot = _i(
  r"^(NFL|NBA|WNBA|MLB|NHL|MLS|EPL|NCAA[A-Z]?|CFB|CBB|UFC|ESPN\+|PPV(?: Event)?|Live Event|Event|Game)\s*[:#|-]?\s*\d{1,3}\s*(?::|$)",
);
final RegExp _movies = _i(
  r"\b(HBO|Cinemax|Max|Showtime|SHO|Starz|StarzEncore|Encore|MGM\+?|Epix|Paramount\+|TCM|Turner Classic|IFC|Sundance|FXM|Flix|Movies?|Cinema|Film|Hallmark Movies|Lifetime Movie|LMN|Sony Movie|Screenpix|AMC\+|Crime ?Movies)\b",
);
final RegExp _kids = _i(
  r"\b(Disney|Nick|Nickelodeon|Nicktoons|TeenNick|Nick Jr|Cartoon|Boomerang|Cartoonito|PBS Kids|Universal Kids|Baby ?TV|BabyFirst|Discovery Family|Toon|Kids?|Teletoon|YTV|Treehouse|Duck ?TV|Sprout)\b",
);
final RegExp _documentary = _i(
  r"\b(Discovery|History|H2|Nat ?Geo|National Geographic|Smithsonian|Animal Planet|Science|Investigation Discovery|ID|Travel|HGTV|Food Network|Cooking|DIY|Magnolia|Destination America|Vice|Curiosity|Love Nature|BBC Earth|Docu\w*|American Heroes|Military)\b",
);
final RegExp _music = _i(
  r"\b(MTV ?(Live|Hits|Classic|2|U)?|VH1|CMT|BET (Jams|Soul|Her)|Stingray|Revolt|AXS|Music|Vevo|Qello|Country Network|Hits)\b",
);
final RegExp _entertainment = _i(
  r"\b(AMC|A&E|Bravo|FX|FXX|TBS|TNT|USA Network|USA|Comedy Central|Paramount Network|Lifetime|Hallmark|Oxygen|Syfy|TLC|Freeform|BET|Pop|truTV|WE ?tv|Reelz|ION|Game Show|GSN|Logo|OWN|Ovation|Cozi|MeTV|Antenna|Grit|Laff|Bounce|Court|Comet|Heroes|Start TV|Decades|Buzzr|Catchy|Story|Get TV|INSP|UP ?TV|Nosey|FYI|TV Land|TV One|Great American|Crime & Investigation|CBN)\b|(?:^|\s)(E!|Charge!)(?=\s|$)",
);
final RegExp _canadaName = _i(
  r"^(CA|CAN|Canada)\s*[:|-]|\b(CBC|CTV|Global News|TSN ?\d?|Sportsnet (One|360|Ontario|Pacific|West|East|World)|Citytv|Crave|Super Channel|Teletoon|YTV|Treehouse|TVA|Noovo|APTN|Much|W Network|HGTV Canada|Food Network Canada)\b",
);
final RegExp _freeName = _i(r"\b(Pluto|Tubi|Xumo|Samsung TV Plus|Stirr|Plex|Roku Channel|Local Now|Distro|FAST)\b");
final RegExp _callSign = RegExp(r"^[KW][A-Z]{2,3}(?:-?(?:DT|TV|CD|LD)\d?)?\b");
final RegExp _networkNumber = RegExp(r"\b(ABC|CBS|NBC|FOX|PBS|CW|MyNetwork|MNT|Telemundo|Univision)\s?\d{1,2}\b");

// Names first, then any server's group-titles. Order matters only for display; a channel joins every rule it matches.
final List<_Rule> _rules = [
  _Rule('NFL', name: _i(r"\bNFL\b"), title: _i(r"^(US[ :|-]*)?NFL\b(?!.*market)")),
  _Rule('MLB', name: _i(r"\bMLB\b"), title: _i(r"^(US[ :|-]*)?MLB\b")),
  _Rule('NBA', name: _i(r"\bNBA\b"), title: _i(r"^(US[ :|-]*)?NBA\b")),
  _Rule('NHL', name: _i(r"\bNHL\b"), title: _i(r"^(US[ :|-]*)?NHL\b")),
  _Rule('Soccer', name: _soccer, title: _i(r"soccer|futbol|fútbol|football \(uk\)|premier league")),
  _Rule('Sports News', name: _sportsNews),
  _Rule('Game Slots', name: _gameSlot, title: _i(r"slot|event|ppv")),
  _Rule('Sports', name: _sportsName, title: _i(r"sport")),
  _Rule('National News', name: _nationalNews),
  _Rule('World News', name: _worldNews),
  _Rule('News', name: _i(r"\b(News|Weather)\b"), title: _i(r"news")),
  _Rule('Movies & Premium', name: _movies, title: _i(r"movie|premium|cinema|film")),
  _Rule('Kids', name: _kids, title: _i(r"kid|child|cartoon|family")),
  _Rule('Documentary & Lifestyle', name: _documentary, title: _i(r"docu|lifestyle|learning|knowledge|nature")),
  _Rule('Music', name: _music, title: _i(r"music")),
  _Rule('Entertainment', name: _entertainment, title: _i(r"entertain|general|variety")),
  _Rule('Canada', name: _canadaName, title: _i(r"canad|^ca\b|^can\b")),
  _Rule('Free Streaming', name: _freeName, title: _i(r"free|fast|pluto|tubi|xumo|samsung|stirr|plex|roku")),
];

// Every league and the sports news channels are sports too, so Sports lists them.
const Set<String> _alsoSports = {'NFL', 'MLB', 'NBA', 'NHL', 'Soccer', 'Sports News', 'Game Slots'};
const Set<String> _alsoNews = {'National News', 'World News'};

const Map<AiringLabel, String> _airingGroup = {
  AiringLabel.sports: 'Sports',
  AiringLabel.news: 'News',
  AiringLabel.kids: 'Kids',
  AiringLabel.movie: 'Movies & Premium',
};

/// Every group the sorter can fill, in display order.
final List<String> mojoGroupNames = [
  ...{for (final rule in _rules) rule.group},
  localStationsGroup,
  otherGroup,
];

final Set<String> _notCallSigns = {
  'KIDS',
  'WWE',
  'WNBA',
  'WPT',
  'WOW',
  'KBS',
  'WFN',
  'WGN AMERICA',
  'WEATHER',
  'WORLD',
};

// A local station's name starts with its call sign: "WTKR CBS 3 Norfolk", "WNYT NBC 13 Albany, NY".
final RegExp _networkCity = _i(
  r"^[KW][A-Z0-9]{2,5}(?:-[A-Z0-9]+)?\s+(?:ABC|CBS|NBC|FOX|CW|MyNet|MyNetwork|PBS|Telemundo|Univision|ION)\b(?:\s+\d+)?\s+(.+)$",
);

/// The market a local channel belongs to, from its name; null when the name carries no city.
String? marketOf(String channelName) {
  final city = _networkCity.firstMatch(channelName.trim())?.group(1)?.trim();
  return city != null && city.length >= 3 ? city : null;
}

/// A channel name without country tags, quality marks and bracketed notes: "US: ESPN 2 HD" -> "ESPN 2".
String normalizeChannelName(String raw) {
  return raw
      .replaceAll(RegExp(r"[\[(][^\])]*[\])]"), ' ')
      .replaceFirst(_i(r"^\s*(US|USA|UK)\s*[:|-]\s*"), '')
      .replaceAll(RegExp(r"[ᴴᴰ]+"), ' ')
      .replaceAll(_i(r"\b(F?HD|UHD|SD|4K|HEVC|H\.?265|1080p|720p|60fps|East|West|Backup|Alt)\b"), ' ')
      .replaceAll(RegExp(r"\s+"), ' ')
      .trim();
}

bool isLocalStation(String raw) {
  final name = raw.trim();
  if (marketOf(name) != null) return true;
  final sign = _callSign.firstMatch(name)?.group(0);
  if (sign != null && !_notCallSigns.contains(sign) && !_notCallSigns.contains(name.toUpperCase())) return true;
  return _networkNumber.hasMatch(name) && !_i(r"\bnews\b").hasMatch(name.replaceFirst(_networkNumber, ''));
}

/// Each group's channel ids (in the channels' order) and the ids nothing placed.
SortResult sortChannels(
  List<SortableChannel> channels, {
  Map<String, List<String>> groupTitles = const {},
  Map<AiringLabel, Set<String>> airing = const {},
}) {
  final groups = <String, List<String>>{
    for (final name in mojoGroupNames)
      if (name != otherGroup) name: <String>[],
  };
  final other = <String>[];
  for (final channel in channels) {
    final name = normalizeChannelName(channel.name);
    final titles = groupTitles[channel.id] ?? const <String>[];
    final hits = <String>{};
    if (isLocalStation(channel.name)) hits.add(localStationsGroup);
    for (final rule in _rules) {
      // A local station's name says its network, not its kind: "WTTG FOX 5" is not a sports channel.
      final byName = !hits.contains(localStationsGroup) && (rule.name?.hasMatch(name) ?? false);
      final byTitle = rule.title != null && titles.any(rule.title!.hasMatch);
      if (byName || byTitle) hits.add(rule.group);
    }
    for (final group in hits.toList()) {
      if (_alsoSports.contains(group)) hits.add('Sports');
      if (_alsoNews.contains(group)) hits.add('News');
    }
    // Only a channel nothing above placed is judged by what it airs: a local station airing a game stays local.
    if (hits.isEmpty) {
      for (final label in AiringLabel.values) {
        if (airing[label]?.contains(channel.id) ?? false) hits.add(_airingGroup[label]!);
      }
    }
    if (hits.isEmpty) other.add(channel.id);
    for (final group in hits) {
      groups[group]?.add(channel.id);
    }
  }
  return SortResult(groups, other);
}

/// The server's groups with the sorter's merged in by name (the server's channels first), the sorter's other
/// groups after them, and Other last. Other leaves out every channel already in a group and every channel
/// the viewer moved into one by hand.
List<ChannelGroup> mergeWithServerGroups(List<ChannelGroup> server, SortResult sorted, Set<String> addedByHand) {
  final merged = <ChannelGroup>[
    for (final group in server)
      () {
        final extra = sorted.groups[group.name];
        if (extra == null || extra.isEmpty) return group;
        final seen = group.channelIds.toSet();
        return ChannelGroup(group.name, [...group.channelIds, ...extra.where((id) => !seen.contains(id))]);
      }(),
  ];
  final onServer = {for (final group in server) group.name};
  sorted.groups.forEach((name, ids) {
    if (!onServer.contains(name)) merged.add(ChannelGroup(name, ids));
  });
  final placed = <String>{};
  for (final group in merged) {
    if (group.name != otherGroup) placed.addAll(group.channelIds);
  }
  final other = [
    for (final id in sorted.other)
      if (!placed.contains(id) && !addedByHand.contains(id)) id,
  ];
  return [...merged.where((group) => group.name != otherGroup), ChannelGroup(otherGroup, other)];
}
