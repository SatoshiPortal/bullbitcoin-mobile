import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

/// The settings hub (`settings-hub`, route `/settings`), as a real frame.
///
/// The rows are a slice of the app's catalogue: their titles are its English
/// labels, one row carries a failing service status, and each opens the
/// manifest entry the app's own row opens. The version footer shows the same
/// `App version: ` line, without a clipboard to copy to.
class SettingsHubFrame extends StatelessWidget {
  const SettingsHubFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsHubPage(
      title: 'Settings',
      searchHint: 'Search settings',
      onSearch: () => AtlasLink.open(context, 'settings-search'),
      entries: [
        SettingsHubEntry(
          title: 'Security PIN',
          icon: Icons.pin_outlined,
          onTap: () => AtlasLink.open(context, 'start-pin-settings'),
        ),
        SettingsHubEntry(
          title: 'Backup',
          icon: Icons.cloud_upload_outlined,
          onTap: () => AtlasLink.open(context, 'backup-settings'),
        ),
        SettingsHubEntry(
          title: 'Bitcoin',
          icon: Icons.currency_bitcoin,
          onTap: () => AtlasLink.open(context, 'settings-wallet'),
        ),
        SettingsHubEntry(
          title: 'Exchange Settings',
          icon: Icons.currency_exchange,
          onTap: () => AtlasLink.open(context, 'exchange-settings'),
        ),
        SettingsHubEntry(
          title: 'App Settings',
          icon: Icons.app_settings_alt_outlined,
          onTap: () => AtlasLink.open(context, 'settings-app'),
        ),
        SettingsHubEntry(
          title: 'Service Status',
          icon: Icons.monitor_heart_outlined,
          leading: const SettingsHealthIcon(
            icon: Icons.monitor_heart_outlined,
            health: SettingsEntryHealth.unhealthy,
          ),
          onTap: () => AtlasLink.open(context, 'settings-service-status'),
        ),
      ],
      appVersion: '1.2.3',
      appVersionLabel: 'App version: ',
    ),
  );
}
