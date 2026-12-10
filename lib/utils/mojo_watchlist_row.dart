import '../media/media_hub.dart';
import '../providers/explore_provider.dart';
import '../services/catalog/catalog_source.dart';

/// MojoPlex: the watchlist (from the connected catalog source, the same row Explore shows) as a Home row
/// (Jim 12/9). It joins the end of Home and can be moved or hidden in Arrange home rows like any other.
MediaHub? mojoWatchlistHub(ExploreProvider? explore) {
  if (explore == null) return null;
  for (final rowHub in explore.rowHubs) {
    if (rowHub.row == CatalogRowId.watchlist && rowHub.hub.items.isNotEmpty) {
      final hub = rowHub.hub;
      return MediaHub(
        id: 'mojo.watchlist',
        identifier: 'mojo.watchlist',
        title: hub.title,
        type: hub.type,
        items: hub.items,
        size: hub.items.length,
      );
    }
  }
  return null;
}

/// [hubs] with the watchlist row appended when there is one.
List<MediaHub> withMojoWatchlist(List<MediaHub> hubs, MediaHub? watchlist) =>
    watchlist == null ? hubs : [...hubs, watchlist];
