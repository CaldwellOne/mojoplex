import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/dpad_reorder_mixin.dart';
import '../../focus/focus_theme.dart';
import '../../focus/input_mode_tracker.dart';
import '../../media/media_hub.dart';
import '../../services/settings_service.dart';
import '../../utils/home_row_layout.dart';
import '../../utils/hub_icons.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/bottom_sheet_page_scaffold.dart';

/// MojoPlex: arrange the home screen. Select a row to move it (up/down, then
/// select to drop it); move right and select the eye to hide or show it.
class HomeRowsSheet extends StatefulWidget {
  /// Every row the home screen currently has, before the user's layout.
  final List<MediaHub> hubs;

  /// Where the order and hidden rows are saved (Home by default).
  final StringListPref orderPref;
  final StringListPref hiddenPref;
  final String title;

  const HomeRowsSheet({
    super.key,
    required this.hubs,
    this.orderPref = SettingsService.homeRowOrder,
    this.hiddenPref = SettingsService.homeRowHidden,
    this.title = 'Home screen rows',
  });

  @override
  State<HomeRowsSheet> createState() => _HomeRowsSheetState();
}

class _HomeRowsSheetState extends State<HomeRowsSheet> with DpadReorderListMixin<MediaHub, HomeRowsSheet> {
  late List<MediaHub> _rows;
  late Set<String> _hidden;

  final FocusNode _listFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  @override
  List<MediaHub> get reorderItems => _rows;

  @override
  set reorderItems(List<MediaHub> value) => _rows = value;

  @override
  int get lastReorderColumn => 1;

  @override
  ScrollController? get reorderScrollController => _scrollController;

  @override
  void onReorderMoveConfirmed() => _saveOrder();

  @override
  void onReorderColumnActivated(int column, int index) {
    if (column == 1) _toggleHidden(index);
  }

  @override
  void initState() {
    super.initState();
    final svc = SettingsService.instance;
    _rows = homeRowsForEditor(widget.hubs, svc.read(widget.orderPref));
    _hidden = svc.read(widget.hiddenPref).toSet();
  }

  @override
  void dispose() {
    _listFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _saveOrder() {
    // Keep keys for rows not loaded right now (another server offline) after
    // the visible ones, so their place is not forgotten.
    final svc = SettingsService.instance;
    final visible = uniqueHomeRowKeys(_rows);
    final visibleSet = visible.toSet();
    final kept = svc.read(widget.orderPref).where((k) => !visibleSet.contains(k));
    svc.write(widget.orderPref, [...visible, ...kept.toSet()]);
  }

  void _toggleHidden(int index) {
    final key = homeRowKey(_rows[index]);
    setState(() {
      if (!_hidden.remove(key)) _hidden.add(key);
    });
    SettingsService.instance.write(widget.hiddenPref, _hidden.toList());
  }

  void _reset() {
    final svc = SettingsService.instance;
    svc.write(widget.orderPref, const <String>[]);
    svc.write(widget.hiddenPref, const <String>[]);
    setState(() {
      _rows = List.of(widget.hubs);
      _hidden = {};
      focusedIndex = 0;
      focusedColumn = 0;
      movingIndex = null;
    });
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      final item = _rows.removeAt(oldIndex);
      _rows.insert(newIndex, item);
    });
    _saveOrder();
  }

  @override
  Widget build(BuildContext context) {
    final isKeyboardMode = InputModeTracker.isKeyboardMode(context);

    return BottomSheetPageScaffold(
      title: widget.title,
      icon: Symbols.view_agenda_rounded,
      action: TextButton(onPressed: _reset, child: const Text('Reset')),
      child: _rows.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No rows loaded yet. Open this screen once so its rows load, then come back.'),
            )
          : Focus(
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
                    key: ValueKey('${homeRowKey(_rows[index])}#$index'),
                    hub: _rows[index],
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
    required MediaHub hub,
    required int index,
    required bool isFocused,
    required bool isMoving,
    int? focusedColumn,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final hidden = _hidden.contains(homeRowKey(hub));

    Color? tileColor;
    if (isMoving) {
      tileColor = colorScheme.primaryContainer;
    } else if (isFocused && focusedColumn == 0) {
      tileColor = colorScheme.surfaceContainerHighest;
    }
    final dim = hidden ? 0.45 : 1.0;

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
          Opacity(opacity: dim, child: AppIcon(hubIconFor(hub), fill: 1)),
        ],
      ),
      title: Opacity(
        opacity: dim,
        child: Text(hub.title, maxLines: 1, overflow: .ellipsis),
      ),
      subtitle: hidden || hub.serverName != null
          ? Text(
              [if (hidden) 'Hidden', ?hub.serverName].join(' · '),
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.6),
              ),
            )
          : null,
      trailing: Container(
        decoration: FocusTheme.focusBackgroundDecoration(
          context,
          isFocused: isFocused && focusedColumn == 1,
          borderRadius: 20,
        ),
        child: IconButton(
          tooltip: hidden ? 'Show row' : 'Hide row',
          icon: AppIcon(hidden ? Symbols.visibility_off_rounded : Symbols.visibility_rounded, fill: 1, size: 20),
          onPressed: () => _toggleHidden(index),
        ),
      ),
    );
  }
}
