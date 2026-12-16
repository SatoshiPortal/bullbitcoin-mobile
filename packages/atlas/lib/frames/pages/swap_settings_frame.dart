import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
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

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) {
      var enabled = autoSwapEnabled;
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
            providerOverride: devMode
                ? (
                    title: 'Provider override',
                    options: const ['Auto', 'Boltz only', 'Trusted only'],
                    selectedIndex: providerIndex,
                    onChanged: (index) => update(() => providerIndex = index),
                  )
                : null,
            // This fixture has no live server editor or connectivity check.
            server: (title: 'Swap server', detail: 'Default', onTap: null),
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
