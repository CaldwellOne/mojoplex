import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../models/catalog/catalog_item.dart';
import '../../providers/seerr_account_provider.dart';
import '../../services/discord_rpc_service.dart';
import '../../services/settings_service.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/catalog_source_logo.dart';
import '../../widgets/focused_scroll_scaffold.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_section.dart';
import '../../utils/dialogs.dart';
import 'seerr_connect_screen.dart';
import 'seerr_settings_screen.dart';
import 'tracker_service_info.dart';

/// Unified hub for all connected services: the watch-progress trackers
/// (Trakt, MyAnimeList, AniList, Simkl) and the Seerr request server. Each
/// row opens its service-specific settings screen.
class ServicesSettingsScreen extends StatelessWidget {
  const ServicesSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return FocusedScrollScaffold(
      title: Text(t.services.title),
      slivers: [
        SliverList(
          delegate: SliverChildListDelegate([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text(
                t.services.hubSubtitle,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            SettingsGroup(children: [for (final info in TrackerServiceInfo.all) _TrackerHubRow(info), _seerr()]),
            // MojoPlex: optional download queues shown on the Requests screen.
            SettingsGroup(
              title: 'Downloads (optional)',
              children: [
                _ArrTextTile(
                  pref: SettingsService.sonarrUrl,
                  icon: Symbols.tv_rounded,
                  title: 'Sonarr address',
                  hint: 'http://host:8989',
                  emptyText: 'Not set',
                ),
                _ArrTextTile(
                  pref: SettingsService.sonarrApiKey,
                  icon: Symbols.key_rounded,
                  title: 'Sonarr API key',
                  hint: 'Settings > General in Sonarr',
                  emptyText: 'Not set',
                  secret: true,
                ),
                _ArrTextTile(
                  pref: SettingsService.radarrUrl,
                  icon: Symbols.movie_rounded,
                  title: 'Radarr address',
                  hint: 'http://host:7878',
                  emptyText: 'Not set',
                ),
                _ArrTextTile(
                  pref: SettingsService.radarrApiKey,
                  icon: Symbols.key_rounded,
                  title: 'Radarr API key',
                  hint: 'Settings > General in Radarr',
                  emptyText: 'Not set',
                  secret: true,
                ),
              ],
            ),
            if (DiscordRPCService.isAvailable)
              SettingsGroup(
                title: t.services.integrations,
                children: [
                  SettingSwitchTile(
                    pref: SettingsService.enableDiscordRPC,
                    icon: Symbols.chat_rounded,
                    title: t.settings.discordRichPresence,
                    subtitle: t.settings.discordRichPresenceDescription,
                  ),
                ],
              ),
            const SizedBox(height: 24),
          ]),
        ),
      ],
    );
  }

  Widget _seerr() => Consumer<SeerrAccountProvider>(
    builder: (context, account, _) => _ServiceHubRow(
      leading: const CatalogSourceLogo(CatalogSourceId.seerr, size: 24),
      title: t.services.names.seerr,
      username: account.isConnected ? account.displayName : null,
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => account.isConnected ? const SeerrSettingsScreen() : const SeerrConnectScreen(),
          ),
        );
      },
    ),
  );
}

/// Hub row for a watch tracker. Owns the `watch` on that service's account
/// provider so only this row rebuilds when the connection state changes.
class _TrackerHubRow extends StatelessWidget {
  final TrackerServiceInfo info;

  const _TrackerHubRow(this.info);

  @override
  Widget build(BuildContext context) {
    final connected = info.isConnected(context);
    return _ServiceHubRow(
      leading: CatalogSourceLogo(info.logoSource, size: 24),
      title: info.displayName,
      username: connected ? info.username(context) : null,
      onTap: () {
        if (connected) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => info.buildSettingsScreen()));
        } else {
          info.startConnection(context);
        }
      },
    );
  }
}

class _ServiceHubRow extends StatelessWidget {
  final Widget leading;
  final String title;

  /// Non-null when connected. When null, the subtitle shows "Not connected".
  final String? username;

  final VoidCallback onTap;

  const _ServiceHubRow({required this.leading, required this.title, required this.username, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return FocusableListTile(
      leading: leading,
      title: Text(title),
      subtitle: Text(username != null ? t.services.connectedAs(username: username!) : t.services.notConnected),
      trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
      onTap: onTap,
    );
  }
}

/// MojoPlex: one text setting (address or API key). Keys are never shown.
class _ArrTextTile extends StatelessWidget {
  final StringPref pref;
  final IconData icon;
  final String title;
  final String hint;
  final String emptyText;
  final bool secret;

  const _ArrTextTile({
    required this.pref,
    required this.icon,
    required this.title,
    required this.hint,
    required this.emptyText,
    this.secret = false,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: SettingsService.instance.listenable(pref),
      builder: (context, value, _) => FocusableListTile(
        leading: AppIcon(icon, fill: 1),
        title: Text(title),
        subtitle: Text(value.isEmpty ? emptyText : (secret ? 'Saved' : value)),
        trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
        onTap: () async {
          final text = await showTextInputDialog(
            context,
            title: title,
            labelText: title,
            hintText: hint,
            initialValue: secret ? null : value,
            allowEmpty: true,
            obscureText: secret,
          );
          if (text != null) await SettingsService.instance.write(pref, text.trim());
        },
      ),
    );
  }
}
