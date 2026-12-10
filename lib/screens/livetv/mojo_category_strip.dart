import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../models/livetv_channel.dart';
import '../../providers/multi_server_provider.dart';
import '../../services/mojo/mojo_category_layout.dart';
import '../../services/mojo/mojo_channel_loader.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/app_icon.dart';
import 'mojo_category_screen.dart';
import 'tabs/categories_tab.dart';

/// MojoPlex: the Mojo TV categories (Sports, Local Stations, News...) as a row
/// of tiles on Home. Hidden when no server has Live TV.
class MojoCategoryStrip extends StatefulWidget {
  const MojoCategoryStrip({super.key});

  @override
  State<MojoCategoryStrip> createState() => _MojoCategoryStripState();
}

class _MojoCategoryStripState extends State<MojoCategoryStrip> {
  // Shared across Home rebuilds for the session; refreshed when stale.
  static List<LiveTvChannel>? _cachedChannels;
  static DateTime? _cachedAt;
  static const _maxAge = Duration(minutes: 15);

  List<MojoCategory> _categories = const [];

  @override
  void initState() {
    super.initState();
    final cached = _cachedChannels;
    if (cached != null) _categories = _build(cached);
    final fresh = _cachedAt != null && DateTime.now().difference(_cachedAt!) < _maxAge;
    if (!fresh) unawaited(_load());
  }

  Future<void> _load() async {
    final multiServer = context.read<MultiServerProvider>();
    if (multiServer.liveTvServers.isEmpty) return;
    final channels = await loadMojoChannels(multiServer);
    if (channels.isEmpty) return;
    _cachedChannels = channels;
    _cachedAt = DateTime.now();
    if (!mounted) return;
    setState(() => _categories = _build(channels));
  }

  List<MojoCategory> _build(List<LiveTvChannel> channels) =>
      buildMojoCategories(channels, isJellyfin: mojoIsJellyfin(context.read<MultiServerProvider>()));

  void _open(MojoCategory category) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MojoCategoryScreen(category: category, allCategories: _categories),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_categories.isEmpty) return const SizedBox.shrink();
    if (SettingsService.instanceOrNull == null) return _buildStrip(context);
    return SettingsBuilder(prefs: mojoCategoryLayoutPrefs, builder: _buildStrip);
  }

  Widget _buildStrip(BuildContext context) {
    final layout = readMojoCategoryLayout();
    final shown = applyMojoCategoryLayout(
      _categories,
      (c) => c.name,
      order: layout.order,
      hidden: layout.hidden,
      favorites: layout.favorites,
    );
    if (shown.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                AppIcon(Symbols.live_tv_rounded, fill: 1, color: theme.colorScheme.onSurface),
                const SizedBox(width: 8),
                Text('Live TV', style: theme.textTheme.titleLarge, maxLines: 1, overflow: .ellipsis),
              ],
            ),
          ),
          SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: shown.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final category = shown[index];
                void onTap() => _open(category);
                return FocusableWrapper(
                  autoScroll: true,
                  onSelect: onTap,
                  child: Material(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      canRequestFocus: false,
                      borderRadius: BorderRadius.circular(14),
                      onTap: onTap,
                      child: SizedBox(
                        width: 128,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              AppIcon(mojoCategoryIcon(category.name), fill: 1, color: theme.colorScheme.primary),
                              Text(category.name, style: theme.textTheme.titleSmall, maxLines: 2, overflow: .ellipsis),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
