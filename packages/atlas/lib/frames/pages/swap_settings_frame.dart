import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/settings_wallet_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

class SwapSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;
  final bool autoSwapEnabled;
  final bool devMode;

  const SwapSettingsFrame({
    required this.entry,
    this.autoSwapEnabled = true,
    this.devMode = false,
    super.key,
  });

  Future<void> _editServer(BuildContext context) {
    const host = 'api.boltz.exchange/v2';
    var address = '';
    var username = '';
    var password = '';
    var testing = false;
    var tested = false;
    return SwapServerEditorContent.show(
      context,
      (_) => StatefulBuilder(
        builder: (context, update) {
          final canTest =
              address.isEmpty && username.isEmpty && password.isEmpty;
          return SwapServerEditorContent(
            title: 'Swap server',
            subtitle: 'The Boltz server used for trustless swaps on this network. Leave empty for the default.',
            address: (
              value: address,
              hint: host,
              onChanged: (value) => update(() => address = value),
            ),
            error: null,
            authSubtitle: 'If the server asks for HTTP basic authentication, enter it here. Leave both empty otherwise.',
            username: (
              value: username,
              hint: 'Username',
              onChanged: (value) => update(() => username = value),
            ),
            password: (
              value: password,
              hint: 'Password',
              onChanged: (value) => update(() => password = value),
            ),
            saveLabel: 'Save',
            onSave: () => Navigator.pop(context),
            resetLabel: 'Reset to default',
            onReset: () => Navigator.pop(context),
            connectionTest: SwapServerTestContent(
              label: testing ? 'Testing…' : 'Test connection',
              host: host,
              testing: testing && canTest,
              onTest: testing || !canTest
                  ? null
                  : () async {
                      update(() {
                        testing = true;
                        tested = false;
                      });
                      await simulateAtlasRefresh();
                      if (!context.mounted) return;
                      update(() {
                        testing = false;
                        tested = true;
                      });
                    },
              outcome: tested && canTest
                  ? (
                      answered: true,
                      title: 'Connected',
                      detail: 'The swap server accepted the request. Swaps can use it.',
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) {
      var enabled = autoSwapEnabled;
      var fallback = false;
      var providerIndex = 0;
      var zeroConfLiquid = true;
      var zeroConfBitcoin = false;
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
                    detail: 'Above 150,000 sats → keep 50,000 sats · max 1.5% · Secure Bitcoin',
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
            providerOverride: devMode
                ? (
                    title: 'Provider override',
                    options: const ['Auto', 'Boltz only', 'Trusted only'],
                    selectedIndex: providerIndex,
                    onChanged: (index) => update(() => providerIndex = index),
                  )
                : null,
            server: network == BitcoinNetwork.regtest
                ? null
                : (
                    title: 'Swap server',
                    detail: 'Default',
                    onTap: () => _editServer(context),
                  ),
            zeroConfHeading: 'Unconfirmed swaps',
            zeroConf: [
              (
                title: 'Accept unconfirmed Liquid payments',
                detail: "Complete a swap to Liquid as soon as the swap provider's payment is seen, without waiting for it to be confirmed.",
                value: zeroConfLiquid,
                onChanged: (value) => update(() => zeroConfLiquid = value),
              ),
              (
                title: 'Accept unconfirmed Bitcoin payments',
                detail: "Complete a swap to Bitcoin as soon as the swap provider's payment is seen, without waiting for it to be confirmed.",
                value: zeroConfBitcoin,
                onChanged: (value) => update(() => zeroConfBitcoin = value),
              ),
            ],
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
