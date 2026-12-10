import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/arr/arr_queue_client.dart';
import '../widgets/app_icon.dart';
import '../widgets/focusable_list_tile.dart';
import '../widgets/settings_page.dart';

/// MojoPlex: read-only Sonarr and Radarr download queues.
class DownloadsQueueScreen extends StatefulWidget {
  const DownloadsQueueScreen({super.key});

  @override
  State<DownloadsQueueScreen> createState() => _DownloadsQueueScreenState();
}

class _DownloadsQueueScreenState extends State<DownloadsQueueScreen> {
  bool _loading = true;
  final List<ArrQueueItem> _items = [];
  final List<String> _errors = [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = <ArrQueueItem>[];
    final errors = <String>[];
    for (final kind in ArrKind.values) {
      final client = ArrQueueClient.fromSettings(kind);
      if (client == null) continue;
      try {
        items.addAll(await client.getQueue());
      } catch (e) {
        errors.add('${kind == ArrKind.sonarr ? 'Sonarr' : 'Radarr'}: $e');
      } finally {
        client.dispose();
      }
    }
    if (!mounted) return;
    setState(() {
      _items
        ..clear()
        ..addAll(items);
      _errors
        ..clear()
        ..addAll(errors);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: const Text('Downloads'),
      actions: [IconButton(icon: const AppIcon(Symbols.refresh_rounded), tooltip: 'Refresh', onPressed: _load)],
      children: [
        for (final e in _errors)
          FocusableListTile(
            leading: const AppIcon(Symbols.error_outline_rounded, fill: 1),
            title: Text(e),
            onTap: _load,
          ),
        for (final item in _items)
          FocusableListTile(
            dense: false,
            leading: AppIcon(item.kind == ArrKind.sonarr ? Symbols.tv_rounded : Symbols.movie_rounded, fill: 1),
            title: Text(item.title),
            subtitle: Text(describeQueueItem(item)),
            onTap: () {},
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_items.isEmpty && _errors.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Nothing is downloading.')),
          ),
      ],
    );
  }
}

/// "S01E02 - Name  |  45%  |  12:30:00 left  |  Downloading"
String describeQueueItem(ArrQueueItem i) {
  final left = i.timeLeft;
  return [
    if (i.episode != null) i.episode!,
    '${i.percent}%',
    if (left != null && left.isNotEmpty) '$left left',
    i.status,
  ].join('  |  ');
}
