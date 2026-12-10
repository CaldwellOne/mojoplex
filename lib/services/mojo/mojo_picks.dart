import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../models/livetv_channel.dart';
import '../../widgets/app_icon.dart';
import '../settings_service.dart';

/// MojoPlex: the user's starred and hidden channels and teams in the Live TV
/// categories (Jim 12/9). Kept on this device, separate from the server's own
/// channel favorites, so they work the same on Plex and Jellyfin channels.

/// A channel's identity across servers: its number and name (the same channel
/// on Plex and Jellyfin shares both).
String mojoChannelKey(LiveTvChannel channel) =>
    '${channel.number?.trim() ?? ''}|${(channel.title ?? channel.callSign ?? '').trim().toLowerCase()}';

String mojoTeamKey(String leaguePath, String teamId) => '$leaguePath:$teamId';

class MojoPicks {
  final StringListPref favoritesPref;
  final StringListPref hiddenPref;
  final Set<String> favorites;
  final Set<String> hidden;

  const MojoPicks._(this.favoritesPref, this.hiddenPref, this.favorites, this.hidden);

  static MojoPicks read(StringListPref favoritesPref, StringListPref hiddenPref) {
    final svc = SettingsService.instanceOrNull;
    return MojoPicks._(
      favoritesPref,
      hiddenPref,
      svc == null ? const {} : svc.read(favoritesPref).toSet(),
      svc == null ? const {} : svc.read(hiddenPref).toSet(),
    );
  }

  static MojoPicks channels() => read(SettingsService.mojoChannelFavorites, SettingsService.mojoChannelHidden);

  static MojoPicks teams() => read(SettingsService.mojoTeamFavorites, SettingsService.mojoTeamHidden);

  /// Starred first (keeping their order), hidden left out unless [showHidden].
  List<T> arrange<T>(List<T> items, String Function(T) keyOf, {bool showHidden = false}) =>
      arrangeMojoPicks(items, keyOf, favorites: favorites, hidden: hidden, showHidden: showHidden);

  int hiddenCount<T>(List<T> items, String Function(T) keyOf) => items.where((i) => hidden.contains(keyOf(i))).length;
}

List<T> arrangeMojoPicks<T>(
  List<T> items,
  String Function(T) keyOf, {
  Set<String> favorites = const {},
  Set<String> hidden = const {},
  bool showHidden = false,
}) {
  final starred = <T>[];
  final rest = <T>[];
  for (final item in items) {
    final key = keyOf(item);
    if (!showHidden && hidden.contains(key)) continue;
    (favorites.contains(key) ? starred : rest).add(item);
  }
  return [...starred, ...rest];
}

void _toggle(StringListPref pref, String key) {
  final svc = SettingsService.instanceOrNull;
  if (svc == null) return;
  final set = svc.read(pref).toSet();
  if (!set.remove(key)) set.add(key);
  svc.write(pref, set.toList());
}

/// Star / hide menu for one channel or team (long press). Completes after a change, so the caller can rebuild.
Future<void> showMojoPickMenu(
  BuildContext context, {
  required String name,
  required String key,
  required MojoPicks picks,
}) {
  final starred = picks.favorites.contains(key);
  final hidden = picks.hidden.contains(key);
  return showDialog<void>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      children: [
        SimpleDialogOption(
          onPressed: () {
            _toggle(picks.favoritesPref, key);
            Navigator.pop(context);
          },
          child: Row(
            children: [
              AppIcon(Symbols.star_rounded, fill: starred ? 0 : 1),
              const SizedBox(width: 16),
              Text(starred ? 'Remove star' : 'Star (show first)'),
            ],
          ),
        ),
        SimpleDialogOption(
          onPressed: () {
            _toggle(picks.hiddenPref, key);
            Navigator.pop(context);
          },
          child: Row(
            children: [
              AppIcon(hidden ? Symbols.visibility_rounded : Symbols.visibility_off_rounded, fill: 1),
              const SizedBox(width: 16),
              Text(hidden ? 'Show again' : 'Hide'),
            ],
          ),
        ),
      ],
    ),
  );
}
