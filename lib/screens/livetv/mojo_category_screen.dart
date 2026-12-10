import 'dart:async';

import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../media/ids.dart';
import '../../models/livetv_channel.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/mojo/espn_league.dart';
import '../../services/mojo/mojo_channel_sort.dart';
import '../../services/mojo/mojo_channel_speeds.dart';
import '../../services/settings_service.dart';
import '../../services/jellyfin_client.dart';
import '../../services/mojo/mojo_picks.dart';
import '../../utils/tone_mapped_logo_image.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focused_scroll_scaffold.dart';
import '../../widgets/optimized_media_image.dart';
import 'live_tv_actions_mixin.dart';
import 'mojo_guide_search.dart';
import 'tabs/categories_tab.dart';

/// One category's channels; choosing one tunes it. Channel up and down stay inside the category.
/// MojoPlex: a league category (NFL, NBA, MLB, NHL) shows its league-wide channels, then its teams (ESPN logos),
/// each opening the team page, like Mojo TV did. Sports and Soccer start with a choice of leagues.
class MojoCategoryScreen extends StatefulWidget {
  final MojoCategory category;

  /// Every category, so a team page can find games on any channel (ESPN, a local station...).
  final List<MojoCategory> allCategories;

  const MojoCategoryScreen({super.key, required this.category, this.allCategories = const []});

  @override
  State<MojoCategoryScreen> createState() => _MojoCategoryScreenState();
}

List<MojoCategory> _orSelf(List<MojoCategory> all, MojoCategory self) => all.isEmpty ? [self] : all;

/// The channels a team's own channel may come from: every sports category's.
List<LiveTvChannel> _sportsChannels(List<MojoCategory> all) {
  final seen = <String>{};
  return [
    for (final c in all)
      if (mojoSportsCategories.contains(c.name))
        for (final ch in c.channels)
          if (seen.add(liveTvChannelScopeKey(ch))) ch,
  ];
}

void _openTeam(BuildContext context, MojoLeague league, EspnTeam team, List<MojoCategory> all) {
  final channels = [
    for (final c in _sportsChannels(all))
      if (channelIsForTeam(c.title ?? c.callSign ?? '', team, nicknames: league.nicknames)) c,
  ];
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => MojoTeamScreen(league: league, team: team, teamChannels: channels, allCategories: all),
    ),
  );
}

IconData _sportIcon(String sport) => switch (sport) {
  'basketball' => Symbols.sports_basketball_rounded,
  'baseball' => Symbols.sports_baseball_rounded,
  'hockey' => Symbols.sports_hockey_rounded,
  'soccer' => Symbols.sports_soccer_rounded,
  _ => Symbols.sports_football_rounded,
};

void _openGame(
  BuildContext context,
  EspnGame game,
  MojoLeague league,
  List<MojoCategory> all,
  void Function(LiveTvChannel) tune,
) => showMojoGameChannels(
  context,
  game: game,
  league: league,
  categories: all,
  multiServer: context.read<MultiServerProvider>(),
  tune: tune,
);

/// Games in progress: score and clock; choosing one finds the channel airing it.
Widget _liveGames(
  List<EspnGame> games, {
  required MojoLeague league,
  required bool autofocusFirst,
  required void Function(EspnGame) onTap,
}) => SliverList.builder(
  itemCount: games.length,
  itemBuilder: (context, index) {
    final g = games[index];
    final away = g.away;
    final home = g.home;
    final score = away?.score != null && home?.score != null
        ? '${away!.abbr} ${away.score} – ${home!.abbr} ${home.score}'
        : '${away?.abbr ?? ''} at ${home?.abbr ?? ''}';
    return _GameRow(
      logos: [away?.logo ?? '', home?.logo ?? ''],
      title: '${away?.name ?? 'TBD'} at ${home?.name ?? 'TBD'}',
      lines: ['$score · ${g.detail}', if (g.networks.isNotEmpty) g.networks.join(', ')],
      live: true,
      autofocus: autofocusFirst && index == 0,
      onTap: () => onTap(g),
    );
  },
);

/// A game (live or upcoming): logos, title, detail lines; choosing it shows where to watch or record.
class _GameRow extends StatelessWidget {
  final List<String> logos;
  final String title;
  final List<String> lines;
  final bool live;
  final bool autofocus;
  final VoidCallback onTap;

  const _GameRow({
    required this.logos,
    required this.title,
    required this.lines,
    required this.onTap,
    this.live = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return FocusableWrapper(
      autofocus: autofocus,
      autoScroll: true,
      useBackgroundFocus: true,
      disableScale: true,
      onSelect: onTap,
      onBack: () => Navigator.pop(context),
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              for (final logo in logos) ...[_TeamLogo(url: logo, size: 40), const SizedBox(width: 6)],
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium, maxLines: 2),
                    for (final (i, line) in lines.indexed)
                      Text(line, style: live && i == 0 ? muted?.copyWith(color: theme.colorScheme.error) : muted),
                  ],
                ),
              ),
              AppIcon(
                live ? Symbols.play_circle_rounded : Symbols.fiber_manual_record_rounded,
                color: live ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MojoCategoryScreenState extends State<MojoCategoryScreen> with LiveTvActionsMixin<MojoCategoryScreen> {
  MojoLeague? get _league => mojoLeagues[widget.category.name];
  List<EspnTeam> _teams = const [];
  List<EspnGame> _live = const [];
  bool _showHidden = false;

  @override
  List<LiveTvChannel> get liveTvChannels => widget.category.channels;

  @override
  void initState() {
    super.initState();
    final league = _league;
    if (league != null) {
      fetchLeagueTeams(league).then((teams) {
        if (mounted) setState(() => _teams = teams);
      });
      fetchLiveGames(league.path).then((games) {
        if (mounted) setState(() => _live = games);
      });
    }
  }

  void _openLeague(MojoLeague league) {
    // NFL, NBA, MLB and NHL have their own category (live games, league channels, teams): open that.
    final own = widget.allCategories.where((c) => c.name == league.name && mojoLeagues.containsKey(c.name));
    if (own.isNotEmpty) return _openSub(own.first);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MojoLeagueScreen(league: league, allCategories: _orSelf(widget.allCategories, widget.category)),
      ),
    );
  }

  /// Choose the home market (a dialog list, works with the remote and touch); the choice is saved.
  Future<void> _pickMarket(List<MojoCategory> markets) async {
    final svc = SettingsService.instanceOrNull;
    if (svc == null) return;
    final current = readMojoLocalMarket();
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Your market'),
        children: [
          for (final (index, m) in markets.indexed)
            ListTile(
              autofocus: m.name.toLowerCase() == current.toLowerCase() || (index == 0 && current.isEmpty),
              title: Text(m.name),
              trailing: m.name.toLowerCase() == current.toLowerCase()
                  ? const AppIcon(Symbols.check_rounded, fill: 1)
                  : null,
              onTap: () => Navigator.pop(context, m.name),
            ),
          if (current.isNotEmpty) ListTile(title: const Text('No market'), onTap: () => Navigator.pop(context, '')),
        ],
      ),
    );
    if (picked != null) await svc.write(SettingsService.mojoLocalMarket, picked);
  }

  void _openSub(MojoCategory sub) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            MojoCategoryScreen(category: sub, allCategories: _orSelf(widget.allCategories, widget.category)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLocal = widget.category.name == localStationsGroup;
    // Local Stations lists its markets instead of every station; Sports and News list their sub-categories.
    final allMarkets = isLocal ? mojoLocalMarkets(widget.category.channels) : const <MojoCategory>[];
    final split = isLocal ? mojoSplitMyMarket(allMarkets, readMojoLocalMarket()) : null;
    final myMarket = split?.mine;
    final subs = isLocal
        ? split!.others
        : [
            for (final name in mojoSubCategories[widget.category.name] ?? const <String>[])
              ...widget.allCategories.where((c) => c.name == name && c.channels.isNotEmpty),
          ];
    final all = isLocal ? const <LiveTvChannel>[] : widget.category.channels;
    final league = _league;
    final choices = mojoLeagueChoices[widget.category.name] ?? const [];
    // Until the teams arrive (or if ESPN is unreachable) this is the plain channel list.
    final leagueWide = _teams.isEmpty || league == null
        ? all
        : [
            for (final c in all)
              if (!_teams.any((t) => channelIsForTeam(c.title ?? c.callSign ?? '', t, nicknames: league.nicknames))) c,
          ];
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(text, style: theme.textTheme.titleLarge),
    );
    final channelPicks = MojoPicks.channels();
    final teamPicks = MojoPicks.teams();
    final shownChannels = channelPicks.arrange(leagueWide, mojoChannelKey, showHidden: _showHidden);
    final teamKey = league == null ? null : (EspnTeam t) => mojoTeamKey(league.path, t.id);
    final shownTeams = teamKey == null ? _teams : teamPicks.arrange(_teams, teamKey, showHidden: _showHidden);
    final hiddenCount =
        channelPicks.hiddenCount(leagueWide, mojoChannelKey) +
        (teamKey == null ? 0 : teamPicks.hiddenCount(_teams, teamKey));
    void changed() {
      if (mounted) setState(() {});
    }

    return FocusedScrollScaffold(
      title: Text(widget.category.name),
      slivers: [
        if (league != null && _live.isNotEmpty) ...[
          SliverToBoxAdapter(child: header('Live now')),
          _liveGames(
            _live,
            league: league,
            autofocusFirst: true,
            onTap: (game) =>
                _openGame(context, game, league, _orSelf(widget.allCategories, widget.category), tuneChannel),
          ),
          SliverToBoxAdapter(child: header('Channels')),
        ],
        if (choices.isNotEmpty) ...[
          SliverToBoxAdapter(child: header('Leagues')),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 170,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.6,
              ),
              itemCount: choices.length,
              itemBuilder: (context, index) =>
                  _LeagueTile(league: choices[index], autofocus: index == 0, onTap: () => _openLeague(choices[index])),
            ),
          ),
          if (subs.isEmpty) SliverToBoxAdapter(child: header('Channels')),
        ],
        if (isLocal && allMarkets.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _MarketPickerRow(
              market: readMojoLocalMarket(),
              onTap: () => _pickMarket(allMarkets).then((_) => changed()),
            ),
          ),
          if (myMarket != null) ...[
            SliverToBoxAdapter(child: header(myMarket.name)),
            SliverList.builder(
              itemCount: myMarket.channels.length,
              itemBuilder: (context, index) =>
                  MojoChannelRow(channel: myMarket.channels[index], onTap: () => tuneChannel(myMarket.channels[index])),
            ),
          ],
        ],
        if (subs.isNotEmpty) ...[
          if (choices.isNotEmpty || _live.isNotEmpty || isLocal)
            SliverToBoxAdapter(child: header(isLocal ? (myMarket != null ? 'Other markets' : 'Markets') : 'More')),
          SliverList.builder(
            itemCount: subs.length,
            itemBuilder: (context, index) => _SubCategoryRow(
              category: subs[index],
              autofocus: !isLocal && choices.isEmpty && _live.isEmpty && index == 0,
              onTap: () => _openSub(subs[index]),
            ),
          ),
          if (shownChannels.isNotEmpty) SliverToBoxAdapter(child: header('Channels')),
        ],
        SliverList.builder(
          itemCount: shownChannels.length,
          itemBuilder: (context, index) {
            final channel = shownChannels[index];
            final key = mojoChannelKey(channel);
            return MojoChannelRow(
              channel: channel,
              autofocus: !isLocal && choices.isEmpty && _live.isEmpty && subs.isEmpty && index == 0,
              starred: channelPicks.favorites.contains(key),
              hidden: channelPicks.hidden.contains(key),
              onTap: () => tuneChannel(channel),
              onLongPress: () => showMojoPickMenu(
                context,
                name: channel.title ?? channel.displayName,
                key: key,
                picks: channelPicks,
              ).then((_) => changed()),
            );
          },
        ),
        if (_teams.isNotEmpty && league != null) ...[
          SliverToBoxAdapter(child: header('Teams')),
          _teamsGrid(
            shownTeams,
            league: league,
            picks: teamPicks,
            autofocusFirst: shownChannels.isEmpty,
            onTap: (team) => _openTeam(context, league, team, _orSelf(widget.allCategories, widget.category)),
            onChanged: changed,
          ),
        ],
        if (hiddenCount > 0 || _showHidden)
          SliverToBoxAdapter(
            child: _ShowHiddenRow(
              count: hiddenCount,
              showing: _showHidden,
              onTap: () => setState(() => _showHidden = !_showHidden),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

Widget _teamsGrid(
  List<EspnTeam> teams, {
  required MojoLeague league,
  required MojoPicks picks,
  required bool autofocusFirst,
  required void Function(EspnTeam) onTap,
  required VoidCallback onChanged,
}) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: 12),
  sliver: SliverGrid.builder(
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 130,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 0.9,
    ),
    itemCount: teams.length,
    itemBuilder: (context, index) {
      final team = teams[index];
      final key = mojoTeamKey(league.path, team.id);
      return _TeamTile(
        team: team,
        autofocus: autofocusFirst && index == 0,
        starred: picks.favorites.contains(key),
        hidden: picks.hidden.contains(key),
        onTap: () => onTap(team),
        onLongPress: () => showMojoPickMenu(context, name: team.name, key: key, picks: picks).then((_) => onChanged()),
      );
    },
  ),
);

/// One league's teams (from the Sports or Soccer league choice).
class MojoLeagueScreen extends StatefulWidget {
  final MojoLeague league;
  final List<MojoCategory> allCategories;

  const MojoLeagueScreen({super.key, required this.league, required this.allCategories});

  @override
  State<MojoLeagueScreen> createState() => _MojoLeagueScreenState();
}

class _MojoLeagueScreenState extends State<MojoLeagueScreen> with LiveTvActionsMixin<MojoLeagueScreen> {
  List<EspnTeam>? _teams;
  List<EspnGame> _live = const [];
  bool _showHidden = false;

  @override
  List<LiveTvChannel> get liveTvChannels => _sportsChannels(widget.allCategories);

  @override
  void initState() {
    super.initState();
    fetchLeagueTeams(widget.league).then((teams) {
      if (mounted) setState(() => _teams = teams);
    });
    fetchLiveGames(widget.league.path).then((games) {
      if (mounted) setState(() => _live = games);
    });
  }

  List<Widget> _teamSlivers(List<EspnTeam> teams) {
    final picks = MojoPicks.teams();
    String keyOf(EspnTeam t) => mojoTeamKey(widget.league.path, t.id);
    final hiddenCount = picks.hiddenCount(teams, keyOf);
    return [
      _teamsGrid(
        picks.arrange(teams, keyOf, showHidden: _showHidden),
        league: widget.league,
        picks: picks,
        autofocusFirst: _live.isEmpty,
        onTap: (team) => _openTeam(context, widget.league, team, widget.allCategories),
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
      if (hiddenCount > 0 || _showHidden)
        SliverToBoxAdapter(
          child: _ShowHiddenRow(
            count: hiddenCount,
            showing: _showHidden,
            onTap: () => setState(() => _showHidden = !_showHidden),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final teams = _teams;
    return FocusedScrollScaffold(
      title: Text(widget.league.name),
      slivers: [
        if (_live.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text('Live now', style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          _liveGames(
            _live,
            league: widget.league,
            autofocusFirst: true,
            onTap: (game) => _openGame(context, game, widget.league, widget.allCategories, tuneChannel),
          ),
        ],
        if (teams == null)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (teams.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(padding: EdgeInsets.all(24), child: Text("Couldn't load the teams. Try again later.")),
          )
        else ...[
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          ..._teamSlivers(teams),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ],
    );
  }
}

class _LeagueTile extends StatelessWidget {
  final MojoLeague league;
  final bool autofocus;
  final VoidCallback onTap;

  const _LeagueTile({required this.league, required this.autofocus, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FocusableWrapper(
      autofocus: autofocus,
      autoScroll: true,
      onSelect: onTap,
      onBack: () => Navigator.pop(context),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppIcon(_sportIcon(league.sport), fill: 1, color: theme.colorScheme.primary),
                Text(league.name, style: theme.textTheme.titleSmall, maxLines: 2, overflow: .ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamTile extends StatelessWidget {
  final EspnTeam team;
  final bool autofocus;
  final bool starred;
  final bool hidden;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _TeamTile({
    required this.team,
    required this.autofocus,
    required this.onTap,
    required this.onLongPress,
    this.starred = false,
    this.hidden = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FocusableWrapper(
      autofocus: autofocus,
      autoScroll: true,
      onSelect: onTap,
      onLongPress: onLongPress,
      onBack: () => Navigator.pop(context),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Opacity(
            opacity: hidden ? 0.4 : 1,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      Expanded(child: _TeamLogo(url: team.logo)),
                      const SizedBox(height: 6),
                      Text(
                        team.short,
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: .ellipsis,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                if (starred)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: AppIcon(Symbols.star_rounded, fill: 1, size: 18, color: theme.colorScheme.primary),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Show 3 hidden" / "Hide them again" at the bottom of a list with hidden channels or teams.
class _ShowHiddenRow extends StatelessWidget {
  final int count;
  final bool showing;
  final VoidCallback onTap;

  const _ShowHiddenRow({required this.count, required this.showing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return FocusableWrapper(
      autoScroll: true,
      useBackgroundFocus: true,
      disableScale: true,
      onSelect: onTap,
      onBack: () => Navigator.pop(context),
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              AppIcon(showing ? Symbols.visibility_off_rounded : Symbols.visibility_rounded, color: color),
              const SizedBox(width: 16),
              Text(
                showing ? 'Hide them again' : 'Show $count hidden',
                style: theme.textTheme.titleMedium?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeamLogo extends StatelessWidget {
  final String url;
  final double? size;

  const _TeamLogo({required this.url, this.size});

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: AppIcon(Symbols.sports_rounded, fill: 1, color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
    if (url.isEmpty) return SizedBox(width: size, height: size, child: fallback);
    return Image(
      image: CachedNetworkImageProvider(url),
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

/// A team's page: its own channel(s), then its upcoming games (ESPN schedule) with when and where they air.
class MojoTeamScreen extends StatefulWidget {
  final MojoLeague league;
  final EspnTeam team;
  final List<LiveTvChannel> teamChannels;
  final List<MojoCategory> allCategories;

  const MojoTeamScreen({
    super.key,
    required this.league,
    required this.team,
    required this.teamChannels,
    this.allCategories = const [],
  });

  @override
  State<MojoTeamScreen> createState() => _MojoTeamScreenState();
}

class _MojoTeamScreenState extends State<MojoTeamScreen> with LiveTvActionsMixin<MojoTeamScreen> {
  List<EspnGame>? _games;
  List<MojoGuideHit>? _onNow;

  @override
  List<LiveTvChannel> get liveTvChannels => [...widget.teamChannels, for (final e in _onNow ?? const []) e.channel];

  @override
  void initState() {
    super.initState();
    fetchTeamSchedule(widget.league.path, widget.team.id).then((games) {
      if (mounted) setState(() => _games = games);
    });
    _loadOnNow();
  }

  /// Every channel airing something about the team right now, found by searching the guide (as Mojo TV did).
  Future<void> _loadOnNow() async {
    final now = DateTime.now();
    final found = await searchMojoGuide(
      multiServer: context.read<MultiServerProvider>(),
      categories: widget.allCategories,
      from: now,
      to: now.add(const Duration(minutes: 1)),
      match: mojoTeamMatcher(widget.team, widget.league),
      skip: {for (final c in widget.teamChannels) liveTvChannelScopeKey(c)},
      isCurrent: () => mounted,
    );
    if (mounted) setState(() => _onNow = found);
  }

  String _when(EspnGame game) {
    if (game.state == 'in') return 'Live now · ${game.detail}';
    final start = game.start;
    if (start == null || game.detail == 'TBD') return game.detail.isEmpty ? 'Date to be announced' : game.detail;
    final loc = MaterialLocalizations.of(context);
    final day = '${loc.formatShortMonthDay(start)} · ${_weekday(start)}';
    return '$day · ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(start))}';
  }

  static String _weekday(DateTime d) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final team = widget.team;
    final channels = widget.teamChannels;
    final games = _games;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(text, style: theme.textTheme.titleLarge),
    );
    return FocusedScrollScaffold(
      title: Text(team.name),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                _TeamLogo(url: team.logo, size: 64),
                const SizedBox(width: 16),
                Expanded(child: Text(team.name, style: theme.textTheme.headlineSmall, maxLines: 2)),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: header('On now')),
        if (_onNow == null)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (_onNow!.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('Nothing about the ${team.short} is on right now', style: muted),
            ),
          )
        else
          SliverList.builder(
            itemCount: _onNow!.length,
            itemBuilder: (context, index) {
              final e = _onNow![index];
              return MojoChannelRow(
                channel: e.channel,
                subtitle: e.program.title,
                autofocus: index == 0,
                onTap: () => tuneChannel(e.channel),
              );
            },
          ),
        SliverToBoxAdapter(child: header(channels.length == 1 ? 'Team channel' : 'Team channels')),
        if (channels.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('No channel for this team in your lineup', style: muted),
            ),
          )
        else
          SliverList.builder(
            itemCount: channels.length,
            itemBuilder: (context, index) =>
                MojoChannelRow(channel: channels[index], onTap: () => tuneChannel(channels[index])),
          ),
        SliverToBoxAdapter(child: header('Upcoming games')),
        if (games == null)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (games.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('No games scheduled', style: muted),
            ),
          )
        else
          SliverList.builder(
            itemCount: games.length,
            itemBuilder: (context, index) {
              final game = games[index];
              final home = game.home?.abbr == team.abbr;
              final opponent = home ? game.away : game.home;
              final live = game.state == 'in';
              final score = live && game.home?.score != null && game.away?.score != null
                  ? '  ${game.away!.abbr} ${game.away!.score} – ${game.home!.abbr} ${game.home!.score}'
                  : '';
              return _GameRow(
                logos: [opponent?.logo ?? ''],
                title: '${home ? 'vs' : 'at'} ${opponent?.name ?? 'TBD'}',
                lines: ['${_when(game)}$score', if (game.networks.isNotEmpty) game.networks.join(', ')],
                live: live,
                onTap: () => _openGame(context, game, widget.league, widget.allCategories, tuneChannel),
              );
            },
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

/// A channel row (logo, name, number); used by category and team pages.
/// A sub-category or market: name, channel count, chevron; opens its own page.
class _SubCategoryRow extends StatelessWidget {
  final MojoCategory category;
  final bool autofocus;
  final VoidCallback onTap;

  const _SubCategoryRow({required this.category, required this.autofocus, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FocusableWrapper(
      autofocus: autofocus,
      autoScroll: true,
      useComfortableZone: true,
      useBackgroundFocus: true,
      disableScale: true,
      onSelect: onTap,
      onBack: () => Navigator.pop(context),
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              AppIcon(mojoCategoryIcon(category.name), fill: 1, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(child: Text(category.name, style: theme.textTheme.titleMedium)),
              Text(
                '${category.channels.length}',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(width: 8),
              AppIcon(Symbols.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class MojoChannelRow extends StatelessWidget {
  final LiveTvChannel channel;
  final bool autofocus;
  final VoidCallback onTap;

  /// What is on (team page "On now").
  final String? subtitle;

  /// Long press: star or hide (category lists).
  final VoidCallback? onLongPress;
  final bool starred;
  final bool hidden;

  const MojoChannelRow({
    super.key,
    required this.channel,
    required this.onTap,
    this.autofocus = false,
    this.subtitle,
    this.onLongPress,
    this.starred = false,
    this.hidden = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final multiServer = context.read<MultiServerProvider>();
    final serverId = serverIdOrNull(channel.serverId);
    final client = serverId == null ? null : multiServer.getClientForServer(serverId);
    final speedServer = mojoSpeedServerOf(client);
    unawaited(MojoSpeedsStore.instance.ensureLoaded(speedServer));
    return FocusableWrapper(
      autofocus: autofocus,
      autoScroll: true,
      useComfortableZone: true,
      useBackgroundFocus: true,
      disableScale: true,
      onSelect: onTap,
      onLongPress: onLongPress,
      onBack: () => Navigator.pop(context),
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Opacity(
          opacity: hidden ? 0.4 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  height: 40,
                  child: channel.thumb != null && client != null
                      ? OptimizedMediaImage.thumb(
                          client: client,
                          imagePath: channel.thumb,
                          width: 56,
                          height: 40,
                          fit: .contain,
                          logoToneTarget: logoToneTargetFor(
                            surface: theme.colorScheme.surface,
                            foreground: theme.colorScheme.onSurface,
                          ),
                        )
                      : Center(
                          child: AppIcon(Symbols.live_tv_rounded, fill: 1, color: theme.colorScheme.onSurfaceVariant),
                        ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MojoSpeedName(
                        name: channel.title ?? channel.displayName,
                        number: channel.number,
                        server: speedServer,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: .ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (starred) ...[
                  AppIcon(Symbols.star_rounded, fill: 1, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                ],
                if (channel.number != null)
                  Text(
                    channel.number!,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Jellyfin server URL a channel's speed file is served from; null for Plex or no client.
String? mojoSpeedServerOf(Object? client) => client is JellyfinClient ? client.connection.baseUrl : null;

/// A channel name with its green feed speed after it ("Name  ·  5.2 Mbps", color #2ED30E, as in Mojo TV).
class MojoSpeedName extends StatelessWidget {
  final String name;
  final String? number;
  final String? server;
  final TextStyle? style;
  const MojoSpeedName({super.key, required this.name, required this.number, required this.server, this.style});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: MojoSpeedsStore.instance.revision,
      builder: (context, _, _) {
        final speed = MojoSpeedsStore.instance.label(server, number, name);
        return Text.rich(
          TextSpan(
            text: name,
            children: [
              if (speed.isNotEmpty)
                TextSpan(
                  text: '  \u00b7  $speed',
                  style: const TextStyle(color: mojoSpeedGreen, fontWeight: FontWeight.w700),
                ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
      },
    );
  }
}

/// "Your market: Norfolk" row at the top of Local Stations; select to change.
class _MarketPickerRow extends StatelessWidget {
  final String market;
  final VoidCallback onTap;
  const _MarketPickerRow({required this.market, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FocusableWrapper(
      autofocus: true,
      autoScroll: true,
      useComfortableZone: true,
      useBackgroundFocus: true,
      disableScale: true,
      onSelect: onTap,
      onBack: () => Navigator.pop(context),
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              AppIcon(Symbols.home_pin_rounded, fill: 1, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  market.isEmpty ? 'Your market: not set' : 'Your market: $market',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text('Change', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(width: 8),
              AppIcon(Symbols.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
