import '../media/media_hub.dart';

/// MojoPlex: the user's own home-row arrangement (order + hidden rows).
///
/// Rows are matched by a stable key built from server, library and the hub's
/// semantic identifier, so the arrangement survives refetches and re-sorts.
String homeRowKey(MediaHub hub) => '${hub.serverId ?? ''}:${hub.libraryId ?? ''}:${hub.identifier ?? hub.id}';

/// Applies [order] and [hidden] to [hubs] without mutating it.
///
/// Rows named in [order] come first, in that order. Rows the user has never
/// arranged (new libraries, new server hubs) follow in their server order, so
/// a new row never jumps into the middle of an arrangement. Hidden rows are
/// dropped. Returns [hubs] itself when nothing changes.
List<MediaHub> applyHomeRowLayout(List<MediaHub> hubs, List<String> order, Set<String> hidden) {
  if (order.isEmpty && hidden.isEmpty) return hubs;
  final rank = <String, int>{};
  for (var i = 0; i < order.length; i++) {
    rank.putIfAbsent(order[i], () => i);
  }
  final indexed = <(int, MediaHub, String)>[
    for (var i = 0; i < hubs.length; i++) (i, hubs[i], homeRowKey(hubs[i])),
  ].where((e) => !hidden.contains(e.$3)).toList();
  indexed.sort((a, b) {
    final ra = rank[a.$3];
    final rb = rank[b.$3];
    if (ra != null && rb != null) {
      final c = ra.compareTo(rb);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    }
    if (ra != null) return -1;
    if (rb != null) return 1;
    return a.$1.compareTo(b.$1);
  });
  final result = [for (final e in indexed) e.$2];
  if (result.length == hubs.length) {
    var same = true;
    for (var i = 0; i < hubs.length; i++) {
      if (!identical(result[i], hubs[i])) {
        same = false;
        break;
      }
    }
    if (same) return hubs;
  }
  return result;
}

/// Every row (hidden ones included) in display order, for the editor.
List<MediaHub> homeRowsForEditor(List<MediaHub> hubs, List<String> order) =>
    List<MediaHub>.of(applyHomeRowLayout(hubs, order, const {}));

/// Deduplicated keys for saving, preserving first occurrence.
List<String> uniqueHomeRowKeys(Iterable<MediaHub> hubs) {
  final seen = <String>{};
  final keys = <String>[];
  for (final h in hubs) {
    final k = homeRowKey(h);
    if (seen.add(k)) keys.add(k);
  }
  return keys;
}
