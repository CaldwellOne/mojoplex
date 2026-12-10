import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/dpad_reorder_mixin.dart';
import '../../focus/focus_theme.dart';
import '../../focus/input_mode_tracker.dart';
import '../../services/mojo/mojo_category_layout.dart';
import '../../services/settings_service.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/bottom_sheet_page_scaffold.dart';
import 'tabs/categories_tab.dart';

/// MojoPlex: arrange the Live TV categories. Drag (or select, move, select) to
/// reorder; the star makes a favorite (favorites always come first); the eye
/// hides a category.
class MojoCategoriesSheet extends StatefulWidget {
  /// Every category name, in the default order.
  final List<String> names;

  const MojoCategoriesSheet({super.key, required this.names});

  @override
  State<MojoCategoriesSheet> createState() => _MojoCategoriesSheetState();
}

class _MojoCategoriesSheetState extends State<MojoCategoriesSheet>
    with DpadReorderListMixin<String, MojoCategoriesSheet> {
  late List<String> _rows;
  late Set<String> _hidden;
  late Set<String> _favorites;

  final FocusNode _listFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  @override
  List<String> get reorderItems => _rows;

  @override
  set reorderItems(List<String> value) => _rows = value;

  @override
  int get lastReorderColumn => 2;

  @override
  ScrollController? get reorderScrollController => _scrollController;

  @override
  void onReorderMoveConfirmed() => _saveOrder();

  @override
  void onReorderColumnActivated(int column, int index) {
    if (column == 1) _toggleFavorite(index);
    if (column == 2) _toggleHidden(index);
  }

  @override
  void initState() {
    super.initState();
    final layout = readMojoCategoryLayout();
    _hidden = {...layout.hidden};
    _favorites = {...layout.favorites};
    _rows = applyMojoCategoryLayout(
      widget.names,
      (n) => n,
      order: layout.order,
      hidden: _hidden,
      favorites: _favorites,
      includeHidden: true,
    );
  }

  @override
  void dispose() {
    _listFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  SettingsService get _svc => SettingsService.instance;

  void _saveOrder() {
    final visible = _rows.toSet();
    final kept = _svc.read(SettingsService.mojoCategoryOrder).where((k) => !visible.contains(k));
    _svc.write(SettingsService.mojoCategoryOrder, [..._rows, ...kept.toSet()]);
  }

  /// Favorites float to the top, so re-sort the list after a star changes.
  void _resort() {
    _rows = applyMojoCategoryLayout(_rows, (n) => n, favorites: _favorites, includeHidden: true);
  }

  void _toggleFavorite(int index) {
    final name = _rows[index];
    setState(() {
      if (!_favorites.remove(name)) _favorites.add(name);
      _resort();
      focusedIndex = _rows.indexOf(name);
    });
    _svc.write(SettingsService.mojoCategoryFavorites, _favorites.toList());
    _saveOrder();
  }

  void _toggleHidden(int index) {
    final name = _rows[index];
    setState(() {
      if (!_hidden.remove(name)) _hidden.add(name);
    });
    _svc.write(SettingsService.mojoCategoryHidden, _hidden.toList());
  }

  void _reset() {
    _svc.write(SettingsService.mojoCategoryOrder, const <String>[]);
    _svc.write(SettingsService.mojoCategoryHidden, const <String>[]);
    _svc.write(SettingsService.mojoCategoryFavorites, const <String>[]);
    setState(() {
      _rows = List.of(widget.names);
      _hidden = {};
      _favorites = {};
      focusedIndex = 0;
      focusedColumn = 0;
      movingIndex = null;
    });
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      final item = _rows.removeAt(oldIndex);
      _rows.insert(newIndex, item);
      _resort();
    });
    _saveOrder();
  }

  @override
  Widget build(BuildContext context) {
    final isKeyboardMode = InputModeTracker.isKeyboardMode(context);
    return BottomSheetPageScaffold(
      title: 'Arrange categories',
      icon: Symbols.view_agenda_rounded,
      action: TextButton(onPressed: _reset, child: const Text('Reset')),
      child: Focus(
        focusNode: _listFocusNode,
        descendantsAreFocusable: false,
        autofocus: isKeyboardMode,
        onKeyEvent: handleReorderKeyEvent,
        child: ReorderableListView.builder(
          shrinkWrap: true,
          scrollController: _scrollController,
          onReorderItem: _onReorder,
          itemCount: _rows.length,
          padding: const EdgeInsets.symmetric(vertical: 8),
          buildDefaultDragHandles: false,
          itemBuilder: (context, index) {
            final isFocused = isKeyboardMode && index == focusedIndex;
            return _buildRow(
              key: ValueKey(_rows[index]),
              name: _rows[index],
              index: index,
              isFocused: isFocused,
              isMoving: index == movingIndex,
              focusedColumn: isFocused ? focusedColumn : null,
            );
          },
        ),
      ),
    );
  }

  Widget _buildRow({
    required Key key,
    required String name,
    required int index,
    required bool isFocused,
    required bool isMoving,
    int? focusedColumn,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final hidden = _hidden.contains(name);
    final favorite = _favorites.contains(name);
    Color? tileColor;
    if (isMoving) {
      tileColor = colorScheme.primaryContainer;
    } else if (isFocused && focusedColumn == 0) {
      tileColor = colorScheme.surfaceContainerHighest;
    }
    final dim = hidden ? 0.45 : 1.0;
    Widget button(int column, String tooltip, IconData icon, Color? color, VoidCallback onPressed, {double fill = 1}) =>
        Container(
          decoration: FocusTheme.focusBackgroundDecoration(
            context,
            isFocused: isFocused && focusedColumn == column,
            borderRadius: 20,
          ),
          child: IconButton(
            tooltip: tooltip,
            icon: AppIcon(icon, fill: fill, size: 20, color: color),
            onPressed: onPressed,
          ),
        );
    return ListTile(
      key: key,
      tileColor: tileColor,
      leading: Row(
        mainAxisSize: .min,
        children: [
          ReorderableDragStartListener(
            index: index,
            child: AppIcon(
              isMoving ? Symbols.swap_vert_rounded : Symbols.drag_indicator_rounded,
              fill: 1,
              color: isMoving ? colorScheme.primary : IconTheme.of(context).color?.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(width: 12),
          Opacity(
            opacity: dim,
            child: AppIcon(mojoCategoryIcon(name), fill: 1, color: colorScheme.primary),
          ),
        ],
      ),
      title: Opacity(
        opacity: dim,
        child: Text(name, maxLines: 1, overflow: .ellipsis),
      ),
      subtitle: hidden ? const Text('Hidden', style: TextStyle(fontSize: 11)) : null,
      trailing: Row(
        mainAxisSize: .min,
        children: [
          button(
            1,
            favorite ? 'Remove from favorites' : 'Favorite',
            Symbols.star_rounded,
            favorite ? colorScheme.primary : colorScheme.onSurfaceVariant,
            () => _toggleFavorite(index),
            fill: favorite ? 1 : 0,
          ),
          button(
            2,
            hidden ? 'Show category' : 'Hide category',
            hidden ? Symbols.visibility_off_rounded : Symbols.visibility_rounded,
            null,
            () => _toggleHidden(index),
          ),
        ],
      ),
    );
  }
}
