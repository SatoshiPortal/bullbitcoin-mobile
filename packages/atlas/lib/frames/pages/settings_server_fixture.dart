import 'package:bull_ui/bull_ui.dart' show BullRefreshIndicatorState;
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/settings_tor_frame.dart';
import 'package:network_pages/network_pages.dart'
    show
        ElectrumAdvancedDraft,
        ElectrumAdvancedSheet,
        ElectrumEncryptionDraft,
        ElectrumServerListContent,
        MempoolServerListContent,
        NetworkAddServerButton,
        NetworkOnionHint,
        NetworkServerBody,
        NetworkServerBottomBar,
        NetworkServerEncryptionOption,
        NetworkServerFailureNotice,
        NetworkServerForm,
        NetworkServerHelp,
        NetworkServerIntroduction,
        NetworkServerSheetHeader,
        NetworkServerStatus,
        NetworkServerSubmitButton,
        NetworkServerTile,
        NetworkServerUrlField,
        NetworkSettingsPage,
        TorSettingsSheet,
        showNetworkServerSheet,
        showTorSettingsSheet,
        updateElectrumEncryption;
import 'package:settings_pages/settings_pages.dart' show confirmSettingsChange;

import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

typedef _CustomServer = ({String host, bool enableSsl});

class SettingsServerFixture extends StatefulWidget {
  final bool electrum;

  const SettingsServerFixture({required this.electrum, super.key});

  @override
  State<SettingsServerFixture> createState() => _SettingsServerFixtureState();
}

class _SettingsServerFixtureState extends State<SettingsServerFixture> {
  final _indicator = GlobalKey<BullRefreshIndicatorState>();
  String chain = 'Bitcoin';
  bool busy = false;
  final _inputController = TextEditingController();
  final _custom = <String, List<_CustomServer>>{};
  final _advanced = <String, ElectrumAdvancedDraft>{};
  List<_CustomServer> get _customForChain => _custom[chain] ?? const [];

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (busy) return;
    setState(() => busy = true);
    await simulateAtlasRefresh();
    if (mounted) setState(() => busy = false);
  }

  void _previewOnly() =>
      showAtlasNotice(context, 'Server changes are not applied in the atlas.');

  Future<void> _openTor(BuildContext context) {
    FocusScope.of(context).unfocus();
    return showTorSettingsSheet<void>(
      context,
      const TorSettingsSheet(title: 'Tor Settings', panel: AtlasTorPanel()),
    );
  }

  Future<void> _openAdvanced() async {
    final selected = chain;
    final hasOnion =
        selected == 'Bitcoin' &&
        _customForChain.any(
          (server) => ElectrumUrlParser.isOnionInput(server.host),
        );
    final saved = await showNetworkServerSheet<ElectrumAdvancedDraft>(
      context,
      Builder(
        builder: (context) => ElectrumAdvancedSheet(
          saved:
              _advanced[selected] ??
              const (
                stopGap: '20',
                timeout: '5',
                retry: '5',
                validateDomain: true,
              ),
          copy: (
            title: 'Advanced Options',
            close: 'Close',
            done: 'Done',
            confirm: 'Save',
            reset: 'Reset',
            validateDomain: 'Validate Domain',
            tor: 'Tor',
            invalidNumber: 'Enter a valid number',
            highStopGap: 'High stop gap values significantly increase sync time. Keep the app open in the foreground until the sync completes — backgrounding the app may interrupt it.',
            lowTimeout: (timeout, recommended) =>
                'Your timeout ($timeout seconds) is lower than the recommended value ($recommended seconds) for this Stop Gap.',
            stopGap: (
              label: 'Stop Gap',
              description: 'Empty addresses checked before stopping',
              empty: "Stop Gap can't be empty",
              tooLow: "Stop Gap can't be negative",
              tooHigh: 'Stop Gap seems too high. (Max. 5000)',
              min: 0,
              max: 5000,
            ),
            timeout: (
              label: 'Timeout (seconds)',
              description: null,
              empty: "Timeout can't be empty",
              tooLow: 'Timeout must be positive',
              tooHigh: 'Timeout seems too high. (Max. 300 seconds)',
              min: 1,
              max: 300,
            ),
            retry: (
              label: 'Retry Count',
              description: null,
              empty: "Retry Count can't be empty",
              tooLow: "Retry Count can't be negative",
              tooHigh: null,
              min: 0,
              max: null,
            ),
          ),
          saving: false,
          error: null,
          onTor: hasOnion ? () => _openTor(context) : null,
          onSave: (draft) => Navigator.of(context).pop(draft),
        ),
      ),
    );
    if (!mounted || saved == null) return;
    _advanced[selected] = saved;
    _previewOnly();
  }

  Future<void> _addServer() async {
    final selected = chain;
    final electrum = widget.electrum;
    final form = GlobalKey<FormState>();
    _inputController.clear();
    String? failure;
    ElectrumEncryptionDraft ssl = (
      enabled: true,
      detected: false,
      onion: false,
    );
    final added = await showNetworkServerSheet<_CustomServer>(
      context,
      StatefulBuilder(
        builder: (context, update) {
          void submit() {
            update(() => failure = null);
            if (form.currentState?.validate() != true) return;
            final input = _inputController.text.trim();
            final host = electrum
                ? ElectrumUrlParser.tryParse(input)?.cleanUrl
                : MempoolUrlParser.tryParse(input)?.cleanUrl;
            if (host == null) {
              update(
                () => failure =
                    'Invalid server URL. Enter a valid domain or IP address.',
              );
              return;
            }
            Navigator.of(context).pop((host: host, enableSsl: ssl.enabled));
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
            introduction: electrum
                ? null
                : const NetworkServerIntroduction(
                    description: 'Enter the URL of your custom mempool server. The server will be validated before saving.',
                  ),
            url: NetworkServerUrlField(
              controller: _inputController,
              label: 'Server URL',
              hint: electrum
                  ? 'host:port, e.g. example.com:50001'
                  : 'mempool.example.com',
              validate: (value) => _validate(value, electrum: electrum),
              errorMaxLines: electrum ? null : 3,
              onSubmit: submit,
              onChanged: (value) {
                if (electrum) {
                  update(() => ssl = updateElectrumEncryption(ssl, value));
                } else if (MempoolUrlParser.tryParse(value) case (
                  :final enableSsl,
                  cleanUrl: _,
                )) {
                  update(
                    () => ssl = (
                      enabled: enableSsl,
                      detected: true,
                      onion: false,
                    ),
                  );
                }
              },
            ),
            encryption: electrum && selected == 'Liquid'
                ? null
                : NetworkServerEncryptionOption(
                    label: electrum ? 'Enable SSL' : 'Use SSL',
                    autoDetected: ssl.detected ? '(Auto-detected)' : null,
                    caption: electrum ? null : 'For local (.local, private IPs) and Tor (.onion) servers, SSL is typically disabled. Public IPs and domains should use SSL.',
                    value: ssl.enabled,
                    onChanged: ssl.onion
                        ? null
                        : (value) => update(
                            () => ssl = (
                              enabled: value,
                              detected: false,
                              onion: false,
                            ),
                          ),
                  ),
            children: [
              if (electrum && selected == 'Bitcoin' && ssl.onion)
                NetworkOnionHint(
                  title: 'Tor',
                  description: 'This .onion server is routed through Tor.',
                  onOpenTor: () => _openTor(context),
                ),
              if (electrum && selected == 'Liquid')
                const NetworkServerHelp(
                  message: 'No protocol should be specified, SSL will be used automatically.',
                ),
              if (failure case final message?)
                NetworkServerFailureNotice(message: message),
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
        _customForChain.firstWhere((server) => server.host == host).enableSsl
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
    bool enableSsl = true,
  }) {
    // Electrum onion services are encrypted by Tor even without TLS.
    final encrypted =
        enableSsl || (widget.electrum && ElectrumUrlParser.isOnionInput(host));
    return NetworkServerTile(
      key: ValueKey(host),
      server: (
        title: host,
        status: NetworkServerStatus.online,
        statusLabel: 'Online',
        encrypted: encrypted,
        badgeLabel: encrypted ? 'Encrypted' : 'Unencrypted',
        originLabel: custom ? null : 'Default',
        showDragHandle: widget.electrum && custom,
        disabled: disabled,
        disabledLabel: 'Not Used',
        onDelete: custom ? () => _deleteServer(host) : null,
        deleteTooltip: custom ? 'Delete' : null,
      ),
    );
  }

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
      busy: busy,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      bottom: !electrum && custom.isNotEmpty
          ? null
          : NetworkServerBottomBar(
              button: NetworkAddServerButton(
                label: 'Add Custom Server',
                semanticLabel: 'Add Custom Server',
                onPressed: !electrum && busy ? null : _addServer,
                enabled: electrum ? null : !busy,
              ),
            ),
      body: NetworkServerBody(
        indicatorKey: _indicator,
        onRefresh: _refresh,
        chains: const {'Bitcoin', 'Liquid'},
        selectedChain: chain,
        onChainSelected: (value) => setState(() => chain = value),
        advancedLabel: electrum ? 'Advanced Options' : null,
        onAdvanced: electrum ? _openAdvanced : null,
        children: [
          electrum
              ? ElectrumServerListContent(
                  inUseTitle: 'In use',
                  intro: 'Your wallet syncs through these servers. Add your own to stop relying on ours.',
                  defaultsTitle: 'Default Servers',
                  defaults: [
                    for (final host in hosts)
                      _server(host, custom: false, disabled: custom.isNotEmpty),
                  ],
                  customTitle: 'Custom Servers',
                  defaultsNotice: 'To protect your privacy, default servers are not used while you have your own.',
                  reorderLabel: 'Touch and hold a server, then drag it to change its priority.',
                  custom: [
                    for (final server in custom)
                      _server(
                        server.host,
                        custom: true,
                        disabled: false,
                        enableSsl: server.enableSsl,
                      ),
                  ],
                  onReorder: _reorder,
                )
              : MempoolServerListContent(
                  inUseTitle: 'In use',
                  intro: 'Mempool servers are used for fee estimation and opening the block explorer when viewing transaction details.',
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
                          enableSsl: custom.single.enableSsl,
                        ),
                ),
        ],
      ),
    );
  }

  String? _validate(String? value, {required bool electrum}) {
    final input = value?.trim() ?? '';
    if (electrum) {
      try {
        ElectrumUrlParser.parse(input);
      } on ElectrumUrlValidationError catch (error) {
        return switch (error) {
          ElectrumUrlValidationError.empty => "This field can't be empty",
          ElectrumUrlValidationError.hasProtocol =>
            'Do not include protocol (ssl:// or tcp://).',
          ElectrumUrlValidationError.invalidFormat =>
            'Use host:port format (e.g., example.com:50001)',
        };
      }
    } else {
      if (input.isEmpty) return 'Please enter a server URL';
    }
    return null;
  }
}
