import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/settings_catalogue_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// The settings hub (`settings-hub`, route `/settings`), as a real frame.
///
/// The signed-out mainnet fixture uses the same rows as Settings search.
class SettingsHubFrame extends StatelessWidget {
  const SettingsHubFrame({
    required this.entry,
    super.key,
    this.unlocked = false,
  });

  static const _appVersion = '27.01.0';

  final AtlasEntry entry;
  final bool unlocked;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final accountReady = settingsAccountReady(context);
      final query = GoRouterState.of(context).uri.queryParameters;
      final superuser = unlocked || query['superuser'] == 'true';
      final regtest = settingsFixtureRegtest(context);
      return SettingsHubPage(
        title: 'Settings',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        searchHint: 'Search settings',
        onSearch: () => AtlasLink.open(
          context,
          'settings-search',
          queryParameters: {
            if (accountReady) 'accountReady': 'true',
            if (superuser) 'superuser': 'true',
            if (regtest) 'walletNetwork': 'regtest',
            if (superuser && query['experimental'] == 'true')
              'experimental': 'true',
            if (query['dataBackupAvailable'] == 'true')
              'dataBackupAvailable': 'true',
          },
        ),
        entries: [
          for (final item in settingsCatalogue)
            if (item.home)
              SettingsHubEntry(
                title: item.title,
                icon: switch (item.id) {
                  'backup-settings' => Icons.shield_outlined,
                  'settings-wallet' => Icons.account_balance_wallet_outlined,
                  'settings-service-status' => Icons.monitor_heart_outlined,
                  _ => item.icon,
                },
                subtitle: switch (item.id) {
                  'settings-app' => 'Language, currency, PIN, Tor',
                  'settings-wallet' => 'Payjoin, swaps, servers',
                  'settings-about' => 'Source code and terms',
                  _ => null,
                },
                status: switch (item.id) {
                  'settings-service-status' => const SettingsInlineLabel(
                    'Degraded',
                  ),
                  'exchange-access' => SettingsInlineLabel(
                    accountReady ? 'On · signed in' : 'On · signed out',
                  ),
                  _ => null,
                },
                onTap: () => item.open(context, accountReady: accountReady),
              ),
          if (superuser)
            SettingsHubEntry(
              title: 'Danger Zone',
              subtitle: 'Experimental features and developer tools',
              icon: Icons.warning_amber_rounded,
              isSuperuser: true,
              onTap: () => AtlasLink.open(
                context,
                'settings-danger-zone',
                queryParameters: {if (regtest) 'walletNetwork': 'regtest'},
              ),
            ),
        ],
        appVersion: _appVersion,
        appVersionLabel: 'App version: ',
        copyVersionLabel: 'Copy app version',
        onCopyVersion: () =>
            Clipboard.setData(const ClipboardData(text: _appVersion)),
      );
    },
  );
}
