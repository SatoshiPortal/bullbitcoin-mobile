import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

typedef _CustomServer = ({String host, bool encrypted});

class SettingsServerFixture extends StatefulWidget {
  final bool electrum;

  const SettingsServerFixture({required this.electrum, super.key});

  @override
  State<SettingsServerFixture> createState() => _SettingsServerFixtureState();
}

class _SettingsServerFixtureState extends State<SettingsServerFixture> {
  String chain = 'Bitcoin';
  bool busy = false;
  final _inputController = TextEditingController();
  final _custom = <String, List<_CustomServer>>{};
  List<_CustomServer> get _customForChain => _custom[chain] ?? const [];

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (busy) return;
    setState(() => busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted) setState(() => busy = false);
  }

  void _previewOnly() =>
      showAtlasNotice(context, 'Server changes are not applied in the atlas.');

  Future<void> _addServer() async {
    final selected = chain;
    final electrum = widget.electrum;
    final form = GlobalKey<FormState>();
    _inputController.clear();
    var encrypted = true;
    final added = await showNetworkServerSheet<_CustomServer>(
      context,
      StatefulBuilder(
        builder: (context, update) {
          void submit() {
            if (form.currentState?.validate() != true) return;
            final input = _inputController.text.trim();
            final host = electrum ? input : _mempoolUri(input)?.authority;
            if (host == null) return;
            Navigator.of(context).pop((host: host, encrypted: encrypted));
          }

          return NetworkServerForm(
            formKey: form,
            header: NetworkServerSheetHeader(
              title: 'Add Custom Server',
              closeLabel: electrum ? 'Close' : 'Cancel',
              onClose: () => Navigator.of(context).pop(),
            ),
            submit: NetworkServerSubmitButton(
              label: electrum ? 'Add Server' : 'Save',
              onSubmit: submit,
            ),
            children: [
              if (!electrum)
                const NetworkServerIntroduction(
                  description: 'Enter the URL of your custom mempool server. The server will be validated before saving.',
                  info: 'Mempool servers are used for fee estimation and opening the block explorer when viewing transaction details.',
                ),
              NetworkServerUrlField(
                controller: _inputController,
                label: 'Server URL',
                hint: electrum
                    ? '$selected Mainnet Server URL'
                    : 'https://mempool.space',
                validate: (value) => _validate(value, electrum: electrum),
                onSubmit: submit,
              ),
              if (!electrum || selected == 'Bitcoin')
                NetworkServerEncryptionOption(
                  label: electrum ? 'Enable SSL' : 'Use SSL',
                  value: encrypted,
                  onChanged: (value) => update(() => encrypted = value),
                ),
              NetworkServerHelp(
                message: switch ((electrum, selected)) {
                  (true, 'Liquid') => 'No protocol should be specified, SSL will be used automatically.',
                  (true, _) => 'Enter server address in format: host:port (e.g., example.com:50001)',
                  (false, _) => 'For local (.local, private IPs) and Tor (.onion) servers, SSL is typically disabled. Public IPs and domains should use SSL.',
                },
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || added == null) return;
    setState(() {
      _custom[selected] = [
        if (widget.electrum)
          for (final server in _custom[selected] ?? <_CustomServer>[])
            if (server.host != added.host) server,
        added,
      ];
    });
    _previewOnly();
  }

  Future<void> _deleteServer(String host) async {
    final selected = chain;
    final electrum = widget.electrum;
    final scheme =
        _customForChain.firstWhere((server) => server.host == host).encrypted
        ? 'ssl'
        : 'tcp';
    final confirmed = await confirmSettingsChange(
      context,
      title: electrum ? 'Delete Custom Server' : 'Delete Custom Server?',
      message: electrum
          ? [
              if (_customForChain.length == 1) 'Privacy Notice:\n\nUsing your own node ensures that no third party can link your IP address with your transactions. By deleting your last custom server, you will be connecting to a BullBitcoin server.\n',
              'Are you sure you want to delete this server?\n\n$scheme://$host',
            ].join('\n\n')
          : 'Are you sure you want to delete this custom mempool server? The default server will be used instead.',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    setState(() {
      _custom[selected] = [
        for (final server in _custom[selected] ?? <_CustomServer>[])
          if (server.host != host) server,
      ];
    });
  }

  void _reorder(int from, int to) {
    setState(() {
      final servers = [..._customForChain];
      final host = servers.removeAt(from);
      servers.insert(from < to ? to - 1 : to, host);
      _custom[chain] = servers;
    });
  }

  Widget _server(
    String host, {
    required bool custom,
    required bool disabled,
    bool encrypted = true,
  }) => NetworkServerTile(
    key: ValueKey(host),
    server: (
      title: host,
      status: NetworkServerStatus.online,
      statusLabel: 'Online',
      encrypted: encrypted,
      badgeLabel: encrypted ? 'Encrypted' : 'Unencrypted',
      showDragHandle: widget.electrum && custom,
      disabled: disabled,
      disabledLabel: 'Not Used',
      onDelete: custom ? () => _deleteServer(host) : null,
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
                onPressed: !electrum && busy ? null : _addServer,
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
                      for (final server in custom)
                        _server(
                          server.host,
                          custom: true,
                          disabled: false,
                          encrypted: server.encrypted,
                        ),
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
                        : _server(
                            custom.single.host,
                            custom: true,
                            disabled: false,
                            encrypted: custom.single.encrypted,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Uri? _mempoolUri(String input) =>
      Uri.tryParse(input.contains('://') ? input : 'https://$input');

  String? _validate(String? value, {required bool electrum}) {
    final input = value?.trim() ?? '';
    if (electrum) {
      final uri = Uri.tryParse('ssl://$input');
      if (uri == null ||
          uri.host.isEmpty ||
          !uri.hasPort ||
          input.contains('://')) {
        return 'Use host:port format (e.g., example.com:50001)';
      }
    } else {
      final uri = _mempoolUri(input);
      if (uri == null || uri.host.isEmpty) return 'Enter a server URL';
    }
    return null;
  }
}
