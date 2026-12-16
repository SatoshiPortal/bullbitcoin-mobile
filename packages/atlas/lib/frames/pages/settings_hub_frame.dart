import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/settings_catalogue_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The settings hub (`settings-hub`, route `/settings`), as a real frame.
///
/// The signed-out mainnet fixture uses the same rows as Settings search.
class SettingsHubFrame extends StatelessWidget {
  const SettingsHubFrame({required this.entry, super.key});

  static const _appVersion = '27.01.0';

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final accountReady = settingsAccountReady(context);
      return SettingsHubPage(
        title: 'Settings',
        searchHint: 'Search settings',
        onSearch: () => AtlasLink.open(
          context,
          'settings-search',
          queryParameters: {if (accountReady) 'accountReady': 'true'},
        ),
        entries: [
          for (final item in settingsCatalogueFor(accountReady: accountReady))
            if (item.home)
              SettingsHubEntry(
                title: item.title,
                icon: item.icon,
                leading: switch (item.id) {
                  'settings-service-status' => SettingsHealthIcon(
                    icon: item.icon,
                    health: SettingsEntryHealth.unhealthy,
                  ),
                  'source-code' => const SettingsSourceCodeIcon(),
                  _ => null,
                },
                onTap: () => item.open(context),
              ),
        ],
        appVersion: _appVersion,
        appVersionLabel: 'App version: ',
        onCopyVersion: () =>
            Clipboard.setData(const ClipboardData(text: _appVersion)),
      );
    },
  );
}
