import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SettingsSearchFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsSearchFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsSearchPageView(
      hint: 'Search settings',
      startTyping: 'Start typing to see results.',
      noResults: 'No settings found.',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      search: (query) => [
        for (final (title, icon, id, parent) in [
          ('App', Icons.app_settings_alt, 'settings-app', ''),
          ('Bitcoin', Icons.currency_bitcoin, 'settings-wallet', ''),
          (
            'Permissions',
            Icons.verified_user_outlined,
            'settings-permissions',
            'App',
          ),
          ('Tor Settings', Icons.vpn_lock, 'settings-tor', 'App'),
          ('Quick Actions', Icons.tune, 'settings-quick-actions', 'App'),
          ('Payjoin', Icons.compare_arrows, 'settings-payjoin', 'Bitcoin'),
          ('Electrum Server', Icons.hub, 'settings-electrum', 'Bitcoin'),
          ('Mempool Server', Icons.memory, 'settings-mempool', 'Bitcoin'),
          (
            'Service Status',
            Icons.monitor_heart,
            'settings-service-status',
            '',
          ),
          ('Logs', Icons.article, 'settings-logs', ''),
        ])
          if (title.toLowerCase().contains(query.trim().toLowerCase()))
            (
              id: id,
              title: title,
              breadcrumbs: ['Settings', if (parent.isNotEmpty) parent, title],
              icon: icon,
              isSuperuser: false,
              onOpen: () => AtlasLink.open(context, id),
            ),
      ],
    ),
  );
}
