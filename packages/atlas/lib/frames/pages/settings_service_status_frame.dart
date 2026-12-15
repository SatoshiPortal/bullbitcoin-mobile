import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show SliverList, SliverPadding;

class SettingsServiceStatusFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsServiceStatusFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _ServiceFixture(),
  );
}

class _ServiceFixture extends StatefulWidget {
  const _ServiceFixture();

  @override
  State<_ServiceFixture> createState() => _ServiceFixtureState();
}

class _ServiceFixtureState extends State<_ServiceFixture> {
  final indicator = GlobalKey<BullRefreshIndicatorState>();
  String checked = '09:43';

  @override
  Widget build(BuildContext context) => NetworkSettingsPage(
    title: 'Service Status',
    refreshLabel: 'Refresh service status',
    onRefresh: () => indicator.currentState?.show(),
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
    body: BullPullableBody(
      indicatorKey: indicator,
      onRefresh: () async {
        await simulateAtlasRefresh();
        if (mounted) setState(() => checked = '09:44');
      },
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          sliver: SliverList.list(
            children: [
              for (final label in [
                'Internet connection',
                'Bitcoin Electrum',
                'Liquid Electrum',
                'Payjoin',
                'Exchange rates',
                'Mempool',
                'Tor',
                'RecoverBull',
              ]) ...[
                ServiceStatusRow(
                  label: label,
                  status: label == 'Tor' ? 'Offline' : 'Online',
                  indicator: label == 'Tor'
                      ? ServiceIndicator.offline
                      : ServiceIndicator.online,
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 16),
              Center(
                child: BullText(
                  'Last checked: $checked',
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                  color: context.bull.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
