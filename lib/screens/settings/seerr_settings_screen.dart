import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../models/seerr/seerr_session.dart';
import '../../providers/seerr_account_provider.dart';
import '../../utils/dialogs.dart';
import '../../services/settings_service.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/setting_tile.dart';
import 'settings_utils.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/settings_section.dart';

/// Connected-state settings for the Seerr instance: who is signed in,
/// which instance, and disconnect.
class SeerrSettingsScreen extends StatelessWidget {
  const SeerrSettingsScreen({super.key});

  Future<void> _disconnect(BuildContext context, SeerrAccountProvider account) async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.seerr.disconnectConfirm,
      message: t.seerr.disconnectConfirmBody,
      confirmText: t.common.disconnect,
      isDestructive: true,
    );
    if (!confirmed) return;
    await account.disconnect();
    // build()'s post-frame handler pops the screen once the provider rebuilds
    // with isConnected == false — don't pop here too.
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<SeerrAccountProvider>(
      builder: (context, account, _) {
        final session = account.session;
        // Safety net: if the session got invalidated in the background, bail
        // out — the Services hub row is the entry point for reconnecting.
        if (session == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).pop();
          });
          return SettingsPage(title: Text(t.seerr.title), children: const []);
        }

        final methodLabel = switch (session.method) {
          SeerrAuthMethod.plex => 'Plex',
          SeerrAuthMethod.jellyfin => 'Jellyfin',
          SeerrAuthMethod.emby => 'Emby',
          SeerrAuthMethod.local => t.seerr.email,
          SeerrAuthMethod.quickConnect => t.auth.quickConnect,
        };
        return SettingsPage(
          title: Text(t.seerr.title),
          children: [
            SettingsGroup(
              children: [
                ListTile(
                  leading: const AppIcon(Symbols.account_circle_rounded, fill: 1),
                  title: Text(t.services.connectedAs(username: session.displayName)),
                  subtitle: Text(methodLabel),
                ),
                ListTile(
                  leading: const AppIcon(Symbols.dns_rounded, fill: 1),
                  title: Text(session.instanceLabel.isNotEmpty ? session.instanceLabel : t.seerr.instance),
                  subtitle: Text(session.baseUrl),
                ),
              ],
            ),
            const SizedBox(height: 24),
            // MojoPlex: what to leave out of the suggestion shelves.
            SettingsGroup(
              title: 'Suggestions',
              children: [
                const SettingSwitchTile(
                  pref: SettingsService.seerrEnglishOnly,
                  icon: Symbols.translate_rounded,
                  title: 'English only',
                  subtitle: 'Hide titles originally made in another language',
                ),
                SettingSelectionTile<int>(
                  pref: SettingsService.seerrMinRating,
                  icon: Symbols.star_rounded,
                  title: 'Minimum rating',
                  subtitleBuilder: (v) => v <= 0 ? 'Any rating' : '$v or higher (TMDB)',
                  options: const [
                    DialogOption(value: 0, title: 'Any rating'),
                    DialogOption(value: 5, title: '5 or higher'),
                    DialogOption(value: 6, title: '6 or higher'),
                    DialogOption(value: 7, title: '7 or higher'),
                  ],
                ),
                SettingSelectionTile<int>(
                  pref: SettingsService.seerrMaxAgeYears,
                  icon: Symbols.calendar_month_rounded,
                  title: 'How recent',
                  subtitleBuilder: (v) => v <= 0 ? 'Any year' : 'Last $v years',
                  options: const [
                    DialogOption(value: 0, title: 'Any year'),
                    DialogOption(value: 5, title: 'Last 5 years'),
                    DialogOption(value: 10, title: 'Last 10 years'),
                    DialogOption(value: 20, title: 'Last 20 years'),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),
            SettingsGroup(
              children: [
                FocusableListTile(
                  leading: AppIcon(Symbols.link_off_rounded, fill: 1, color: Theme.of(context).colorScheme.error),
                  title: Text(t.common.disconnect, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  onTap: () => unawaited(_disconnect(context, account)),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}
