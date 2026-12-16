import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, State, StatefulWidget, Widget;
import 'package:bull_ui/pages.dart';

class SettingsServerFixture extends StatefulWidget {
  final bool electrum;

  const SettingsServerFixture({required this.electrum, super.key});

  @override
  State<SettingsServerFixture> createState() => _SettingsServerFixtureState();
}

class _SettingsServerFixtureState extends State<SettingsServerFixture> {
  String chain = 'Bitcoin';
  bool busy = false;

  Future<void> _refresh() async {
    if (busy) return;
    setState(() => busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted) setState(() => busy = false);
  }

  void _previewOnly() =>
      showAtlasNotice(context, 'Server changes are not applied in the atlas.');

  @override
  Widget build(BuildContext context) {
    final electrum = widget.electrum;
    final host = switch ((electrum, chain)) {
      (true, 'Bitcoin') => 'electrum.bullbitcoin.com:50002',
      (true, _) => 'liquid.network:995',
      (false, 'Bitcoin') => 'mempool.space',
      (false, _) => 'liquid.network',
    };
    final server = NetworkServerTile(
      server: (
        title: host,
        status: NetworkServerStatus.online,
        statusLabel: 'Online',
        encrypted: true,
        badgeLabel: 'Encrypted',
        showDragHandle: false,
        disabled: false,
        disabledLabel: 'Not used',
        onDelete: null,
        deleteTooltip: null,
      ),
    );
    return NetworkSettingsPage(
      title: electrum ? 'Electrum Server' : 'Mempool Server',
      refreshLabel: 'Refresh servers',
      onRefresh: busy ? null : _refresh,
      busy: busy,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      bottom: NetworkServerBottomBar(
        button: NetworkAddServerButton(
          label: 'Custom Server',
          semanticLabel: 'Add Custom Server',
          onPressed: _previewOnly,
          enabled: electrum ? null : true,
        ),
      ),
      body: NetworkServerBody(
        onRefresh: _refresh,
        chains: const {'Bitcoin', 'Liquid'},
        selectedChain: chain,
        onChainSelected: (value) => setState(() => chain = value),
        advancedLabel: electrum ? 'Advanced Options' : null,
        onAdvanced: electrum ? _previewOnly : null,
        children: [
          NetworkServerListInset(
            child: electrum
                ? ElectrumServerListContent(
                    defaultsTitle: 'Default Servers',
                    defaults: [server],
                    customTitle: 'Custom Servers',
                    defaultsNotice: 'To protect your privacy, default servers are not used when custom servers are configured.',
                    reorderLabel: '(Long press to drag and change priority)',
                    custom: const [],
                    onReorder: (_, _) {},
                  )
                : MempoolServerListContent(
                    defaultTitle: 'Default Server',
                    defaultServer: server,
                    customTitle: 'Custom Server',
                    customServer: null,
                  ),
          ),
        ],
      ),
    );
  }
}
