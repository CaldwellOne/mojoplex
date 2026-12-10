import '../settings_service.dart';

/// MojoPlex: the user's own arrangement of the Live TV categories (Jim 12/9:
/// "favorite, rearrange, and hide"). Favorites come first, then the rest; each
/// group keeps the user's order, and categories never arranged keep the default
/// order after the arranged ones. Hidden categories are dropped unless
/// [includeHidden] (the editor shows them dimmed).
List<T> applyMojoCategoryLayout<T>(
  List<T> items,
  String Function(T) nameOf, {
  List<String> order = const [],
  Set<String> hidden = const {},
  Set<String> favorites = const {},
  bool includeHidden = false,
}) {
  final rank = <String, int>{};
  for (var i = 0; i < order.length; i++) {
    rank.putIfAbsent(order[i], () => i);
  }
  final indexed = [
    for (var i = 0; i < items.length; i++)
      if (includeHidden || !hidden.contains(nameOf(items[i]))) (i, items[i]),
  ];
  int compare((int, T) a, (int, T) b) {
    final fa = favorites.contains(nameOf(a.$2));
    final fb = favorites.contains(nameOf(b.$2));
    if (fa != fb) return fa ? -1 : 1;
    final ra = rank[nameOf(a.$2)];
    final rb = rank[nameOf(b.$2)];
    if (ra != null && rb != null && ra != rb) return ra.compareTo(rb);
    if (ra != null && rb == null) return -1;
    if (ra == null && rb != null) return 1;
    return a.$1.compareTo(b.$1);
  }

  indexed.sort(compare);
  return [for (final e in indexed) e.$2];
}

/// The saved arrangement (all empty before settings are ready, as in tests).
({List<String> order, Set<String> hidden, Set<String> favorites}) readMojoCategoryLayout() {
  final svc = SettingsService.instanceOrNull;
  if (svc == null) return (order: const [], hidden: const {}, favorites: const {});
  return (
    order: svc.read(SettingsService.mojoCategoryOrder),
    hidden: svc.read(SettingsService.mojoCategoryHidden).toSet(),
    favorites: svc.read(SettingsService.mojoCategoryFavorites).toSet(),
  );
}

const mojoCategoryLayoutPrefs = [
  SettingsService.mojoCategoryOrder,
  SettingsService.mojoCategoryHidden,
  SettingsService.mojoCategoryFavorites,
];
