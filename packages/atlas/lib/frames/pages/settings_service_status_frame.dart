import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Icons, StatefulBuilder;

class SettingsServiceStatusFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsServiceStatusFrame({required this.entry, super.key});

  @override
  State<SettingsServiceStatusFrame> createState() =>
      _SettingsServiceStatusFrameState();
}

class _SettingsServiceStatusFrameState
    extends State<SettingsServiceStatusFrame> {
  final indicator = GlobalKey<BullRefreshIndicatorState>();
  String checked = '09:43';

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => NetworkSettingsPage(
        compactHeader: true,
        title: 'Status',
        refreshLabel: 'Refresh service status',
        onRefresh: () => indicator.currentState?.requestRefresh(),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        body: ServiceStatusBody(
          indicatorKey: indicator,
          onRefresh: () async {
            await simulateAtlasRefresh();
            if (context.mounted) setPageState(() => checked = '09:44');
          },
          items: [
            for (final label in const [
              'Internet connection',
              'Bitcoin Electrum',
              'Liquid Electrum',
              'Payjoin',
              'Exchange rates',
              'Mempool',
              'Tor',
              'RecoverBull',
            ])
              (
                label: label,
                status: label == 'Tor' ? 'Offline' : 'Online',
                indicator: label == 'Tor'
                    ? ServiceIndicator.offline
                    : ServiceIndicator.online,
              ),
          ],
          lastChecked: 'Last checked: $checked',
          footer: SettingsListRow(
            title: 'Logs',
            icon: Icons.article_outlined,
            onTap: () => AtlasLink.open(context, 'settings-logs'),
          ),
        ),
      ),
    ),
  );
}
