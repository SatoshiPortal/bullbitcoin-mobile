import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_wallet_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

class SwapSettingsFrame extends StatefulWidget {
  final AtlasEntry entry;
  final bool autoSwapEnabled;
  final bool devMode;

  const SwapSettingsFrame({
    required this.entry,
    this.autoSwapEnabled = true,
    this.devMode = false,
    super.key,
  });

  @override
  State<SwapSettingsFrame> createState() => _SwapSettingsFrameState();
}

class _SwapSettingsFrameState extends State<SwapSettingsFrame> {
  static const _host = 'api.boltz.exchange/v2';
  var _tested = false;
  var _testing = false;

  Future<void> _test(
    BuildContext context,
    void Function(VoidCallback) refresh,
  ) async {
    if (_testing) return;
    refresh(() {
      _testing = true;
      _tested = false;
    });
    await simulateAtlasRefresh();
    if (!context.mounted) {
      _testing = false;
      return;
    }
    refresh(() {
      _testing = false;
      _tested = true;
    });
  }

  Future<void> _edit(BuildContext context) {
    var address = '';
    var username = '';
    var password = '';
    return SwapServerEditorContent.show(
      context,
      (context) => StatefulBuilder(
        builder: (context, refresh) => SwapServerEditorContent(
          title: 'Swap server',
          subtitle: 'The Boltz server used for trustless swaps on this network. Leave empty for the default.',
          address: (
            value: address,
            hint: _host,
            onChanged: (value) => refresh(() => address = value),
          ),
          error: null,
          authSubtitle: 'If the server asks for HTTP basic authentication, enter it here. Leave both empty otherwise.',
          username: (
            value: username,
            hint: 'Username',
            onChanged: (value) => refresh(() => username = value),
          ),
          password: (
            value: password,
            hint: 'Password',
            onChanged: (value) => refresh(() => password = value),
          ),
          saveLabel: 'Save',
          onSave: () => Navigator.pop(context),
          test: SwapServerTestContent(
            label: _testing ? 'Testing…' : 'Test connection',
            host: _host,
            testing: _testing,
            onTest: _testing ? null : () => _test(context, refresh),
            outcome: _tested
                ? (
                    answered: true,
                    title: 'Connected',
                    detail: 'The swap server accepted the request. Swaps can use it.',
                  )
                : null,
          ),
          resetLabel: 'Reset to default',
          onReset: () => Navigator.pop(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (_) {
      var enabled = widget.autoSwapEnabled;
      var fallback = false;
      var providerIndex = 0;
      return StatefulBuilder(
        builder: (context, update) {
          final routeUri = GoRouterState.of(context).uri;
          final network = SettingsWalletFrame.networkFromUri(
            routeUri.queryParameters.containsKey('walletNetwork')
                ? routeUri
                : Uri.base,
          );
          final includeAutoSwap = NetworkCapabilities.supports(
            network,
            NetworkCapability.automaticSwaps,
          );
          return SwapsSettingsPage(
            title: 'Swaps',
            onBack: () =>
                AtlasLink.back(context, fallbackEntryId: 'settings-wallet'),
            autoSwapHeading: 'Auto swap',
            autoSwap: includeAutoSwap
                ? (
                    title: 'Auto swap',
                    detail: 'Move funds from Instant (Liquid) to Bitcoin when the balance gets large',
                    value: enabled,
                    onChanged: (value) => update(() => enabled = value),
                  )
                : null,
            autoSwapEditor: includeAutoSwap && enabled
                ? (
                    title: 'Auto swap settings',
                    detail: 'Above 150,000 sats → keep 50,000 sats · max 1.5% · Bitcoin Wallet',
                    onTap: () => AtlasLink.open(context, 'move-autoswap'),
                  )
                : null,
            routingHeading: 'Routing',
            fallback: (
              title: 'Fallback swap provider',
              detail: 'Swaps go through Boltz. When Boltz cannot be reached or does not accept the amount, a trusted provider handles the swap instead and holds the funds until it completes.',
              value: fallback,
              onChanged: (value) => update(() => fallback = value),
            ),
            providerOverride: widget.devMode
                ? (
                    title: 'Provider override',
                    options: const ['Auto', 'Boltz only', 'Trusted only'],
                    selectedIndex: providerIndex,
                    onChanged: (index) => update(() => providerIndex = index),
                  )
                : null,
            server: (
              title: 'Swap server',
              detail: 'Default',
              onTap: () => _edit(context),
            ),
            recoveryHeading: 'Recovery',
            recovery: (
              title: 'Recover a swap',
              detail: null,
              onTap: () => AtlasLink.open(context, 'move-swap-restore'),
            ),
          );
        },
      );
    },
  );
}
