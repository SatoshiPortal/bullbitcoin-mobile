import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, SliverList, SliverPadding;

class SettingsServerFixture extends StatefulWidget {
  final bool electrum;

  const SettingsServerFixture({required this.electrum, super.key});

  @override
  State<SettingsServerFixture> createState() => _SettingsServerFixtureState();
}

class _SettingsServerFixtureState extends State<SettingsServerFixture> {
  final indicator = GlobalKey<BullRefreshIndicatorState>();
  String chain = 'Bitcoin';

  void _previewOnly() => BullSnackBar.show(
    context,
    message: 'Server changes are not applied in the atlas.',
  );

  @override
  Widget build(BuildContext context) {
    final electrum = widget.electrum;
    final host = switch ((electrum, chain)) {
      (true, 'Bitcoin') => 'ssl://electrum.bullbitcoin.com:50002',
      (true, _) => 'ssl://liquid.network:995',
      (false, 'Bitcoin') => 'https://mempool.space',
      (false, _) => 'https://liquid.network',
    };
    return NetworkSettingsPage(
      title: electrum ? 'Electrum Server' : 'Mempool Server',
      refreshLabel: 'Refresh servers',
      onRefresh: () => indicator.currentState?.show(),
      busy: false,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      bottom: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Semantics(
            label: 'Add Custom Server',
            button: true,
            onTap: _previewOnly,
            excludeSemantics: true,
            child: BullButton.primary(
              label: 'Custom Server',
              iconData: Icons.add,
              iconFirst: true,
              onPressed: _previewOnly,
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: BullPullableBody(
          indicatorKey: indicator,
          onRefresh: simulateAtlasRefresh,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.list(
                children: [
                  BullSegmented(
                    height: 48,
                    fitLabels: true,
                    items: const {'Bitcoin', 'Liquid'},
                    initialValue: chain,
                    onSelected: (value) => setState(() => chain = value),
                  ),
                  const Gap(16),
                  Text(
                    electrum ? 'Default Servers' : 'Default Server',
                    style: context.bullType.label.copyWith(
                      color: context.bull.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                  const Gap(8),
                  BullSettingsEntryItem(icon: Icons.dns_outlined, title: host),
                ],
              ),
            ),
          ],
          bottomChild: electrum
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: BullAdvancedOptionsLink(
                    label: 'Advanced Options',
                    onPressed: _previewOnly,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
