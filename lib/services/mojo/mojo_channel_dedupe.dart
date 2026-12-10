import '../../models/livetv_channel.dart';

/// MojoPlex: the same Mojo channel often comes from two servers (Plex's DVR and
/// Jellyfin's Live TV). Keep one copy per channel (same number and name), in the
/// first copy's place. Jellyfin's copy wins, because friends only get Live TV
/// through Jellyfin (Jim 12/9); a copy with a logo beats one without.
List<LiveTvChannel> dedupeMojoChannels(List<LiveTvChannel> channels, bool Function(LiveTvChannel) isJellyfin) {
  int score(LiveTvChannel c) => ((c.thumb?.isNotEmpty ?? false) ? 2 : 0) + (isJellyfin(c) ? 1 : 0);
  final order = <String>[];
  final best = <String, LiveTvChannel>{};
  for (final channel in channels) {
    final title = (channel.title ?? channel.callSign ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty) {
      final key = liveTvChannelScopeKey(channel);
      order.add(key);
      best[key] = channel;
      continue;
    }
    final key = '${channel.number?.trim() ?? ''}\u0000$title';
    final current = best[key];
    if (current == null) {
      order.add(key);
      best[key] = channel;
    } else if (score(channel) > score(current)) {
      best[key] = channel;
    }
  }
  return [for (final key in order) best[key]!];
}
