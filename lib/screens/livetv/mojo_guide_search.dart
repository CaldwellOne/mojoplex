import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../media/media_server_client.dart';
import '../../models/livetv_channel.dart';
import '../../models/livetv_program.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/mojo/espn_league.dart';
import '../../utils/app_logger.dart';
import '../../utils/live_tv_matching.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import 'live_tv_server_iteration.dart';
import 'livetv_recording_actions.dart';
import 'tabs/categories_tab.dart';

/// MojoPlex: find the channels whose guide shows a team or a game (Jim 12/9: "it did a search when
/// you clicked into a team"). Used by team pages (On now, a game's channels) and league Live now rows.

typedef MojoGuideHit = ({LiveTvChannel channel, LiveTvProgram program, MediaServerClient client});

/// How strongly a guide entry names what we look for: [full] names (a whole team name) count on any
/// channel; [nickname] alone ("Bills at Jets") only on a sports channel.
typedef MojoGuideMatch = ({bool full, bool nickname});

/// Guide entries that overlap [from]..[to] and match, one per channel, channels in [skip] left out.
/// [categories] are the (deduped) Mojo categories: only their channels count.
Future<List<MojoGuideHit>> searchMojoGuide({
  required MultiServerProvider multiServer,
  required List<MojoCategory> categories,
  required DateTime from,
  required DateTime to,
  required MojoGuideMatch Function(String text) match,
  Set<String> skip = const {},
  bool Function()? isCurrent,
}) async {
  final channels = <String, LiveTvChannel>{};
  final sports = <String>{};
  for (final category in categories) {
    final isSports = mojoSportsCategories.contains(category.name);
    for (final c in category.channels) {
      final key = liveTvChannelScopeKey(c);
      channels[key] = c;
      if (isSports) sports.add(key);
    }
  }
  final fromS = from.millisecondsSinceEpoch ~/ 1000;
  final toS = to.millisecondsSinceEpoch ~/ 1000;
  final programs = <(LiveTvProgram, MediaServerClient)>[];
  await forEachLiveTvServer(
    multiServer,
    resolveClient: multiServer.getClientForServer,
    isCurrent: isCurrent,
    body: (client, _) async {
      // Jellyfin filters on start time, so look back far enough to catch a game already under way.
      final found = await client.liveTv.fetchSchedule(
        from: from.toUtc().subtract(const Duration(hours: 5)),
        to: to.toUtc(),
      );
      programs.addAll([for (final p in found) (p, client)]);
    },
    onError: (client, serverInfo, error, stackTrace) =>
        appLogger.w('Mojo guide search: schedule from ${serverInfo.serverId} failed', error: error),
  );
  programs.sort((a, b) => (a.$1.beginsAt ?? 0).compareTo(b.$1.beginsAt ?? 0));
  final hits = <MojoGuideHit>[];
  final seen = <String>{...skip};
  for (final (program, client) in programs) {
    if ((program.beginsAt ?? toS) >= toS || (program.endsAt ?? 0) <= fromS) continue;
    final m = match('${program.title} ${program.grandparentTitle ?? ''}');
    if (!m.full && !m.nickname) continue;
    for (final entry in channels.entries) {
      if (!liveTvProgramMatchesChannel(program, entry.value)) continue;
      if ((m.full || sports.contains(entry.key)) && seen.add(entry.key)) {
        hits.add((channel: entry.value, program: program, client: client));
      }
      break;
    }
  }
  return hits;
}

/// A guide entry about [team].
MojoGuideMatch Function(String) mojoTeamMatcher(EspnTeam team, MojoLeague league) =>
    (text) => (
      full: programNamesTeamFully(text, team, nicknames: league.nicknames),
      nickname: league.nicknames && programNamesTeamNickname(text, team),
    );

/// A guide entry about one game: either full team name, or both nicknames.
MojoGuideMatch Function(String) mojoGameMatcher(EspnGame game, MojoLeague league) {
  EspnTeam? asTeam(EspnSide? s) =>
      s == null ? null : EspnTeam(id: '', abbr: s.abbr, name: s.name, short: s.short, logo: s.logo);
  final home = asTeam(game.home);
  final away = asTeam(game.away);
  return (text) {
    bool full(EspnTeam? t) => t != null && programNamesTeamFully(text, t, nicknames: league.nicknames);
    bool nick(EspnTeam? t) => t != null && programNamesTeamNickname(text, t);
    return (full: full(home) || full(away), nickname: league.nicknames && nick(home) && nick(away));
  };
}

/// The channels a game is on, from the guide around its start: watch (if on now) or record.
Future<void> showMojoGameChannels(
  BuildContext context, {
  required EspnGame game,
  required MojoLeague league,
  required List<MojoCategory> categories,
  required MultiServerProvider multiServer,
  required void Function(LiveTvChannel channel) tune,
}) async {
  final start = game.start;
  if (start == null) {
    showSnackBar(context, 'No start time yet, so it is not in the guide');
    return;
  }
  final live = game.state == 'in';
  final now = DateTime.now();
  final from = live ? now : start.subtract(const Duration(minutes: 30));
  final to = live ? now.add(const Duration(minutes: 1)) : start.add(const Duration(minutes: 45));
  final hits = await searchMojoGuide(
    multiServer: multiServer,
    categories: categories,
    from: from,
    to: to,
    match: mojoGameMatcher(game, league),
    isCurrent: () => context.mounted,
  );
  if (!context.mounted) return;
  if (hits.isEmpty) {
    showSnackBar(
      context,
      live ? 'Not found in your guide right now' : 'Not in your guide yet (guides cover about two weeks)',
    );
    return;
  }
  final nowS = now.millisecondsSinceEpoch ~/ 1000;
  final title = '${game.away?.name ?? 'TBD'} at ${game.home?.name ?? 'TBD'}';
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      children: [
        for (final hit in hits) ...[
          if ((hit.program.beginsAt ?? nowS + 1) <= nowS && (hit.program.endsAt ?? 0) > nowS)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext);
                tune(hit.channel);
              },
              child: _optionRow(Symbols.play_arrow_rounded, 'Watch on ${hit.channel.displayName}', hit.program.title),
            )
          else if (hit.client.liveTvDvr != null)
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext);
                recordProgram(context, hit.client, hit.program);
              },
              child: _optionRow(
                Symbols.fiber_manual_record_rounded,
                'Record on ${hit.channel.displayName}',
                hit.program.title,
              ),
            )
          else
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext),
              child: _optionRow(Symbols.tv_rounded, 'On ${hit.channel.displayName}', hit.program.title),
            ),
        ],
      ],
    ),
  );
}

Widget _optionRow(IconData icon, String text, String detail) => Row(
  children: [
    AppIcon(icon, fill: 1),
    const SizedBox(width: 16),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    ),
  ],
);
