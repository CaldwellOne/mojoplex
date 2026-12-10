import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../models/seerr/seerr_request.dart';
import '../models/seerr/seerr_request_entry.dart';
import '../providers/seerr_account_provider.dart';
import '../services/arr/arr_queue_client.dart';
import '../services/seerr/seerr_client.dart';
import '../services/seerr/seerr_constants.dart';
import '../utils/dialogs.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/app_icon.dart';
import '../widgets/focusable_list_tile.dart';
import '../widgets/settings_builder.dart';
import '../widgets/settings_page.dart';
import '../services/settings_service.dart';
import 'downloads_queue_screen.dart';

/// MojoPlex: the Seerr request list. Newest first. Admins can approve or
/// decline pending requests; the "Downloads" row shows Sonarr/Radarr queues
/// when either is set up in Settings > Services.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestRow {
  final SeerrRequestEntry entry;
  final SeerrRequestTitle? title;
  const _RequestRow(this.entry, this.title);
}

class _RequestsScreenState extends State<RequestsScreen> {
  static const _pageSize = 20;
  final List<_RequestRow> _rows = [];
  bool _loading = true;
  bool _hasMore = false;
  String? _error;
  String? _origin;

  SeerrClient? get _client => context.read<SeerrAccountProvider>().catalogClient;

  bool get _isAdmin {
    final perms = context.read<SeerrAccountProvider>().permissions ?? 0;
    return seerrHasPermission(perms, [SeerrPermission.admin]);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    final client = _client;
    if (client == null) {
      setState(() {
        _loading = false;
        _error = 'Seerr is not connected.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _rows.clear();
    });
    try {
      _origin ??= await client.tmdbImageProxyUrl().catchError((_) => null) ?? 'https://image.tmdb.org';
      final page = await client.getRequests(take: _pageSize, skip: _rows.length);
      final titles = await Future.wait(
        page.items.map((e) async {
          try {
            return await client.getRequestTitle(e);
          } catch (_) {
            return null;
          }
        }),
      );
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < page.items.length; i++) {
          _rows.add(_RequestRow(page.items[i], titles[i]));
        }
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load requests. $e';
      });
    }
  }

  Future<void> _manage(_RequestRow row) async {
    final client = _client;
    if (client == null || !_isAdmin || row.entry.status != SeerrRequestStatus.pending) return;
    final name = row.title?.title ?? 'this request';
    final choice = await showOptionPickerDialog<String>(
      context,
      title: name,
      options: const [
        (icon: Symbols.check_rounded, label: 'Approve', value: 'approve'),
        (icon: Symbols.close_rounded, label: 'Decline', value: 'decline'),
      ],
    );
    if (choice == null) return;
    try {
      if (choice == 'approve') {
        await client.approveRequest(row.entry.id);
      } else {
        await client.declineRequest(row.entry.id);
      }
      if (mounted) await _load(reset: true);
    } catch (e) {
      if (mounted) showErrorSnackBar(context, 'That did not work. $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = _isAdmin;
    return SettingsPage(
      title: const Text('Requests'),
      actions: [
        IconButton(
          icon: const AppIcon(Symbols.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: () => _load(reset: true),
        ),
      ],
      children: [
        SettingsBuilder(
          prefs: const [
            SettingsService.sonarrUrl,
            SettingsService.sonarrApiKey,
            SettingsService.radarrUrl,
            SettingsService.radarrApiKey,
          ],
          builder: (context) =>
              !ArrQueueClient.isConfigured(ArrKind.sonarr) && !ArrQueueClient.isConfigured(ArrKind.radarr)
              ? const SizedBox.shrink()
              : FocusableListTile(
                  leading: const AppIcon(Symbols.download_rounded, fill: 1),
                  title: const Text('Downloads'),
                  subtitle: const Text('Sonarr and Radarr queues'),
                  trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DownloadsQueueScreen())),
                ),
        ),
        if (_error != null)
          FocusableListTile(
            leading: const AppIcon(Symbols.error_outline_rounded, fill: 1),
            title: Text(_error!),
            subtitle: const Text('Select to try again'),
            onTap: () => _load(reset: true),
          ),
        for (final row in _rows)
          FocusableListTile(
            dense: false,
            leading: _Poster(url: _posterUrl(row.title?.posterPath)),
            title: Text(_titleText(row)),
            subtitle: Text(_subtitleText(row)),
            trailing: admin && row.entry.status == SeerrRequestStatus.pending
                ? const AppIcon(Symbols.more_vert_rounded)
                : null,
            onTap: admin && row.entry.status == SeerrRequestStatus.pending ? () => _manage(row) : null,
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_rows.isEmpty && _error == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No requests yet.')),
          )
        else if (_hasMore)
          FocusableListTile(
            leading: const AppIcon(Symbols.expand_more_rounded),
            title: const Text('Show more'),
            onTap: () => _load(),
          ),
      ],
    );
  }

  String? _posterUrl(String? path) => path == null || path.isEmpty || _origin == null ? null : '$_origin/t/p/w185$path';

  static String _titleText(_RequestRow row) {
    final t = row.title;
    if (t == null) return 'Request ${row.entry.id}';
    return t.year == null ? t.title : '${t.title} (${t.year})';
  }

  static String _subtitleText(_RequestRow row) {
    final e = row.entry;
    final parts = [e.statusLabel, if (e.requestedBy != null) 'by ${e.requestedBy}', if (e.is4k) '4K'];
    return parts.join(' - ');
  }
}

class _Poster extends StatelessWidget {
  final String? url;
  const _Poster({required this.url});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: 60,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: url == null
            ? const ColoredBox(color: Colors.black26, child: Icon(Icons.movie_outlined))
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black26, child: Icon(Icons.movie_outlined)),
              ),
      ),
    );
  }
}
