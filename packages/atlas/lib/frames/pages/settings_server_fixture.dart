import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, State, StatefulWidget, Widget;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;

class SettingsServerFixture extends StatefulWidget {
  final bool electrum;

  const SettingsServerFixture({required this.electrum, super.key});

  @override
  State<SettingsServerFixture> createState() => _SettingsServerFixtureState();
}

class _SettingsServerFixtureState extends State<SettingsServerFixture> {
  String chain = 'Bitcoin';
  bool busy = false;
  final _custom = <String, List<String>>{};
  List<String> get _customForChain => _custom[chain] ?? const [];

  Future<void> _refresh() async {
    if (busy) return;
    setState(() => busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted) setState(() => busy = false);
  }

  void _previewOnly() =>
      showAtlasNotice(context, 'Server changes are not applied in the atlas.');

  void _addDemoServers() {
    setState(() {
      _custom[chain] = widget.electrum
          ? ['electrum-one.example:50002', 'electrum-two.example:50002']
          : ['mempool.example'];
    });
    _previewOnly();
  }

  void _reorder(int from, int to) {
    setState(() {
      final servers = [..._customForChain];
      final host = servers.removeAt(from);
      servers.insert(from < to ? to - 1 : to, host);
      _custom[chain] = servers;
    });
  }

  Widget _server(String host, {required bool custom, required bool disabled}) =>
      NetworkServerTile(
        key: ValueKey(host),
        server: (
          title: host,
          status: NetworkServerStatus.online,
          statusLabel: 'Online',
          encrypted: true,
          badgeLabel: 'Encrypted',
          showDragHandle: widget.electrum && custom,
          disabled: disabled,
          disabledLabel: 'Not used',
          onDelete: custom
              ? () => setState(
                  () => _custom[chain] = [
                    for (final candidate in _customForChain)
                      if (candidate != host) candidate,
                  ],
                )
              : null,
          deleteTooltip: custom ? 'Delete' : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final electrum = widget.electrum;
    final hosts = switch ((electrum, chain)) {
      (true, 'Bitcoin') => const [
        'fulcrum.bullbitcoin.com:50002',
        'wes.bullbitcoin.com:50002',
      ],
      (true, _) => const ['les.bullbitcoin.com:995'],
      (false, 'Bitcoin') => const ['mempool.bullbitcoin.com'],
      (false, _) => const ['liquid.bullbitcoin.com'],
    };
    final custom = _customForChain;
    return NetworkSettingsPage(
      title: electrum ? 'Electrum Server' : 'Mempool Server',
      refreshLabel: 'Refresh servers',
      onRefresh: busy ? null : _refresh,
      busy: busy,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      bottom: !electrum && custom.isNotEmpty
          ? null
          : NetworkServerBottomBar(
              button: NetworkAddServerButton(
                label: 'Custom Server',
                semanticLabel: 'Add Custom Server',
                onPressed: !electrum && busy ? null : _addDemoServers,
                enabled: electrum ? null : !busy,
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
                    defaults: [
                      for (final host in hosts)
                        _server(
                          host,
                          custom: false,
                          disabled: custom.isNotEmpty,
                        ),
                    ],
                    customTitle: 'Custom Servers',
                    defaultsNotice: 'To protect your privacy, default servers are not used when custom servers are configured.',
                    reorderLabel: '(Long press to drag and change priority)',
                    custom: [
                      for (final host in custom)
                        _server(host, custom: true, disabled: false),
                    ],
                    onReorder: _reorder,
                  )
                : MempoolServerListContent(
                    defaultTitle: 'Default Server',
                    defaultServer: _server(
                      hosts.single,
                      custom: false,
                      disabled: custom.isNotEmpty,
                    ),
                    customTitle: 'Custom Server',
                    customServer: custom.isEmpty
                        ? null
                        : _server(custom.single, custom: true, disabled: false),
                  ),
          ),
        ],
      ),
    );
  }
}
