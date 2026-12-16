import 'package:atlas/frames/atlas_links.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SettingsServerFixture extends StatefulWidget {
  final bool electrum;

  const SettingsServerFixture({required this.electrum, super.key});

  @override
  State<SettingsServerFixture> createState() => _SettingsServerFixtureState();
}

class _SettingsServerFixtureState extends State<SettingsServerFixture> {
  final indicator = GlobalKey<RefreshIndicatorState>();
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
      bottom: NetworkAddServerButton(
        label: 'Custom Server',
        semanticLabel: 'Add Custom Server',
        onPressed: _previewOnly,
      ),
      body: NetworkServerBody(
        indicatorKey: indicator,
        onRefresh: () async {},
        chains: const {'Bitcoin', 'Liquid'},
        selectedChain: chain,
        onChainSelected: (value) => setState(() => chain = value),
        advancedLabel: electrum ? 'Advanced Options' : null,
        onAdvanced: electrum ? _previewOnly : null,
        children: [
          NetworkServerSection(
            title: electrum ? 'Default Servers' : 'Default Server',
            items: [
              BullSettingsEntryItem(icon: Icons.dns_outlined, title: host),
            ],
          ),
        ],
      ),
    );
  }
}
