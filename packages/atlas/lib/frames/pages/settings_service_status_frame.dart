import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_pages/network_pages.dart';

class SettingsServiceStatusFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsServiceStatusFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final state = AtlasFixtureVariants.of(context, entry.id);
      return ServiceStatusPage(
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        onOpenLogs: () => AtlasLink.open(context, 'settings-logs'),
        onRefresh: () async {
          await simulateAtlasRefresh();
          if (context.mounted) {
            AtlasFixtureVariants.select(context, entry.id, 'refreshed');
          }
        },
        services: const {
          ServiceStatusKind.internet: ServiceAvailability.online,
          ServiceStatusKind.bitcoin: ServiceAvailability.online,
          ServiceStatusKind.liquid: ServiceAvailability.online,
          ServiceStatusKind.payjoin: ServiceAvailability.online,
          ServiceStatusKind.prices: ServiceAvailability.online,
          ServiceStatusKind.mempool: ServiceAvailability.online,
          ServiceStatusKind.tor: ServiceAvailability.offline,
          ServiceStatusKind.recoverBull: ServiceAvailability.online,
        },
        checkedTime: state == 'refreshed' ? '09:44' : '09:43',
      );
    },
  );
}
