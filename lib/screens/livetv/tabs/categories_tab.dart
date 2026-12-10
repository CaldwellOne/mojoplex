import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/focusable_wrapper.dart';
import '../../../media/ids.dart';
import '../../../media/media_backend.dart';
import '../../../models/livetv_channel.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../services/mojo/mojo_category_layout.dart';
import '../../../services/mojo/mojo_channel_dedupe.dart';
import '../../../services/settings_service.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/settings_builder.dart';
import '../mojo_categories_sheet.dart';
import '../../../services/mojo/mojo_channel_sort.dart';
import '../../../widgets/app_icon.dart';
import '../mojo_category_screen.dart';

/// MojoPlex: the channels sorted into Sports, News, Local Stations and the rest (the Mojo TV home categories).
/// Works for any server's channels because the sorter reads only their names.
class MojoCategory {
  final String name;
  final List<LiveTvChannel> channels;
  const MojoCategory(this.name, this.channels);
}

IconData mojoCategoryIcon(String group) => switch (group) {
  'NFL' || 'Sports' || 'Sports News' || 'Game Slots' => Symbols.sports_football_rounded,
  'MLB' => Symbols.sports_baseball_rounded,
  'NBA' => Symbols.sports_basketball_rounded,
  'NHL' => Symbols.sports_hockey_rounded,
  'Soccer' => Symbols.sports_soccer_rounded,
  'National News' || 'World News' || 'News' => Symbols.newspaper_rounded,
  'Movies & Premium' => Symbols.movie_rounded,
  'Kids' => Symbols.child_care_rounded,
  'Music' => Symbols.music_note_rounded,
  'Local Stations' => Symbols.location_on_rounded,
  'Canada' => Symbols.public_rounded,
  _ => Symbols.live_tv_rounded,
};

// The order the categories are listed in: the ones Jim opens most first.
const List<String> _displayOrder = [
  'Sports',
  'Local Stations',
  'News',
  'NFL',
  'NBA',
  'MLB',
  'NHL',
  'Soccer',
  'Sports News',
  'Game Slots',
  'National News',
  'World News',
  'Movies & Premium',
  'Entertainment',
  'Kids',
  'Documentary & Lifestyle',
  'Music',
  'Canada',
  'Free Streaming',
  otherGroup,
];

/// Categories listed inside another one, not on the top list (Jim 12/9). NFL, NBA, MLB and NHL are reached
/// through the Sports league tiles; the rest are rows on their parent's page.
const Map<String, List<String>> mojoSubCategories = {
  'Sports': ['Soccer', 'Sports News', 'Game Slots'],
  'News': ['National News', 'World News'],
};
const Set<String> _nested = {
  'NFL',
  'NBA',
  'MLB',
  'NHL',
  'Soccer',
  'Sports News',
  'Game Slots',
  'National News',
  'World News',
};

bool mojoTopLevelCategory(String name) => !_nested.contains(name);

/// Local stations split by market ("Norfolk"), A to Z; stations whose name carries no city come last.
List<MojoCategory> mojoLocalMarkets(List<LiveTvChannel> channels) {
  final byMarket = <String, List<LiveTvChannel>>{};
  final rest = <LiveTvChannel>[];
  for (final channel in channels) {
    final market = marketOf(channel.title ?? channel.callSign ?? '');
    if (market == null) {
      rest.add(channel);
    } else {
      (byMarket[market.replaceFirst(RegExp(r',\s*[A-Z]{2}$'), '').trim()] ??= []).add(channel);
    }
  }
  final names = byMarket.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [
    for (final name in names) MojoCategory(name, byMarket[name]!),
    if (rest.isNotEmpty) MojoCategory('Other local stations', rest),
  ];
}

/// The viewer's own market (matched A-Z-insensitively) pulled out of [markets]; the rest keep their order.
({MojoCategory? mine, List<MojoCategory> others}) mojoSplitMyMarket(List<MojoCategory> markets, String? myMarket) {
  final want = myMarket?.trim().toLowerCase() ?? '';
  if (want.isEmpty) return (mine: null, others: markets);
  final index = markets.indexWhere((m) => m.name.toLowerCase() == want);
  if (index < 0) return (mine: null, others: markets);
  return (mine: markets[index], others: [...markets.sublist(0, index), ...markets.sublist(index + 1)]);
}

/// The saved home market ('' before settings are ready, as in tests).
String readMojoLocalMarket() => SettingsService.instanceOrNull?.read(SettingsService.mojoLocalMarket) ?? '';

/// Whether a channel comes from a Jellyfin (or Emby) server rather than Plex.
bool Function(LiveTvChannel) mojoIsJellyfin(MultiServerProvider multiServer) => (channel) {
  final id = serverIdOrNull(channel.serverId);
  final backend = id == null ? null : multiServer.getClientForServer(id)?.backend;
  return backend != null && backend != MediaBackend.plex;
};

/// The non-empty categories for [channels], in display order. With [isJellyfin], a channel that
/// two servers both carry is listed once (see [dedupeMojoChannels]).
List<MojoCategory> buildMojoCategories(List<LiveTvChannel> channels, {bool Function(LiveTvChannel)? isJellyfin}) {
  final unique = isJellyfin == null ? channels : dedupeMojoChannels(channels, isJellyfin);
  final byId = {for (final channel in unique) liveTvChannelScopeKey(channel): channel};
  final sorted = sortChannels([
    for (final entry in byId.entries) SortableChannel(entry.key, entry.value.title ?? entry.value.callSign ?? ''),
  ]);
  List<LiveTvChannel> resolve(List<String> ids) => [for (final id in ids) ?byId[id]];
  return [
    for (final name in _displayOrder)
      if (name == otherGroup)
        if (sorted.other.isNotEmpty) MojoCategory(name, resolve(sorted.other)) else ...[]
      else if (sorted.groups[name]?.isNotEmpty ?? false)
        MojoCategory(name, resolve(sorted.groups[name]!)),
  ];
}

class CategoriesTab extends StatefulWidget {
  final List<LiveTvChannel> channels;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  const CategoriesTab({super.key, required this.channels, this.onNavigateUp, this.onBack});

  @override
  State<CategoriesTab> createState() => CategoriesTabState();
}

class CategoriesTabState extends State<CategoriesTab> {
  final _firstTileFocusNode = FocusNode(debugLabel: 'mojo_category_first');
  List<MojoCategory> _categories = const [];

  @override
  void initState() {
    super.initState();
    _categories = _build();
  }

  List<MojoCategory> _build() =>
      buildMojoCategories(widget.channels, isJellyfin: mojoIsJellyfin(context.read<MultiServerProvider>()));

  @override
  void didUpdateWidget(CategoriesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.channels, widget.channels)) _categories = _build();
  }

  @override
  void dispose() {
    _firstTileFocusNode.dispose();
    super.dispose();
  }

  /// Focus the first category (called from the parent when the tab bar navigates down).
  void focusContent() {
    if (_firstTileFocusNode.context != null) _firstTileFocusNode.requestFocus();
  }

  void _open(MojoCategory category) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MojoCategoryScreen(category: category, allCategories: _categories),
      ),
    );
  }

  void _arrange() {
    OverlaySheetController.showAdaptive(
      context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MojoCategoriesSheet(
        names: [
          for (final c in _categories)
            if (mojoTopLevelCategory(c.name)) c.name,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_categories.isEmpty) {
      return const Center(child: Text('No channels to sort yet'));
    }
    if (SettingsService.instanceOrNull == null) return _buildList(context);
    return SettingsBuilder(prefs: mojoCategoryLayoutPrefs, builder: _buildList);
  }

  Widget _buildList(BuildContext context) {
    final theme = Theme.of(context);
    final layout = readMojoCategoryLayout();
    final shown = applyMojoCategoryLayout(
      [
        for (final c in _categories)
          if (mojoTopLevelCategory(c.name)) c,
      ],
      (c) => c.name,
      order: layout.order,
      hidden: layout.hidden,
      favorites: layout.favorites,
    );
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: shown.length + 1,
      itemBuilder: (context, index) {
        if (index == shown.length) {
          // Last row: arrange (reorder, favorite, hide) the categories.
          return FocusableWrapper(
            focusNode: index == 0 ? _firstTileFocusNode : null,
            autoScroll: true,
            useBackgroundFocus: true,
            disableScale: true,
            onSelect: _arrange,
            onNavigateUp: index == 0 ? widget.onNavigateUp : null,
            onBack: widget.onBack,
            child: InkWell(
              canRequestFocus: false,
              onTap: _arrange,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    AppIcon(Symbols.tune_rounded, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'Arrange categories',
                        style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final category = shown[index];
        final favorite = layout.favorites.contains(category.name);
        void onTap() => _open(category);
        return FocusableWrapper(
          focusNode: index == 0 ? _firstTileFocusNode : null,
          autoScroll: true,
          useBackgroundFocus: true,
          disableScale: true,
          onSelect: onTap,
          onNavigateUp: index == 0 ? widget.onNavigateUp : null,
          onBack: widget.onBack,
          child: InkWell(
            canRequestFocus: false,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  AppIcon(mojoCategoryIcon(category.name), fill: 1, color: theme.colorScheme.primary),
                  const SizedBox(width: 16),
                  Flexible(child: Text(category.name, style: theme.textTheme.titleMedium)),
                  if (favorite) ...[
                    const SizedBox(width: 6),
                    AppIcon(Symbols.star_rounded, fill: 1, size: 18, color: theme.colorScheme.primary),
                  ],
                  const Spacer(),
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
      },
    );
  }
}
