import '../../models/livetv_channel.dart';
import '../../models/livetv_dvr.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/livetv/live_tv_server_iteration.dart';
import '../../utils/app_logger.dart';
import '../../utils/live_tv_matching.dart';

/// MojoPlex: loads every Live TV channel the same way the Live TV screen does
/// (enabled Plex DVR channels only, deduped, scoped for tuning and favorites),
/// for places outside that screen such as the Home category tiles.
Future<List<LiveTvChannel>> loadMojoChannels(MultiServerProvider multiServer) async {
  final all = <LiveTvChannel>[];
  final seen = <String>{};
  await forEachLiveTvServer(
    multiServer,
    resolveClient: multiServer.getClientForServer,
    dedupeByServerId: false,
    body: (client, serverInfo) async {
      final liveTv = client.liveTv;
      final source = await liveTv.buildFavoriteChannelSource(lineup: serverInfo.lineup);
      final enabled = _enabledKeys(serverInfo);
      final sourceTitle = _sourceTitle(serverInfo);
      final channels = await liveTv.fetchChannels(lineup: serverInfo.lineup);
      for (final channel in channels) {
        if (enabled != null && !enabled.contains(channel.key)) continue;
        final scoped = channel.copyWith(
          liveDvrKey: serverInfo.dvrKey,
          liveTvSourceTitle: sourceTitle,
          favoriteSource: source,
          favoriteStoreKey: liveTv.favoriteStoreKey,
        );
        if (seen.add(liveTvChannelScopeKey(scoped))) all.add(scoped);
      }
    },
    onError: (client, serverInfo, error, stackTrace) {
      appLogger.w('Mojo categories: channels from ${serverInfo.serverId} failed', error: error);
    },
  );
  return all;
}

Set<String>? _enabledKeys(LiveTvServerInfo serverInfo) {
  final matching = serverInfo.dvrs.where((dvr) => dvr.key == serverInfo.dvrKey).toList();
  final dvrs = matching.isNotEmpty ? matching : serverInfo.dvrs;
  final keys = <String>{};
  var hasMappings = false;
  for (final LiveTvDvr dvr in dvrs) {
    if (dvr.channelMappings.isEmpty) continue;
    hasMappings = true;
    for (final m in dvr.channelMappings) {
      if (m.enabled == true && m.channelKey != null) keys.add(m.channelKey!);
    }
  }
  return hasMappings ? keys : null;
}

String? _sourceTitle(LiveTvServerInfo serverInfo) {
  for (final dvr in serverInfo.dvrs) {
    if (dvr.key == serverInfo.dvrKey) {
      return liveTvNonEmpty(dvr.lineupTitle) ?? liveTvNonEmpty(dvr.lineupURL) ?? liveTvNonEmpty(dvr.lineup);
    }
  }
  return liveTvNonEmpty(serverInfo.lineup);
}
