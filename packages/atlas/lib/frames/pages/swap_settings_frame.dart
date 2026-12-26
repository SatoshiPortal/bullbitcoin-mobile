import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_wallet_frame.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapServerEditorContent, SwapServerTestContent, SwapsSettingsPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

class SwapSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapSettingsFrame({required this.entry, super.key});

  Future<void> _editServer(BuildContext context, AtlasWalletSession session) {
    const host = 'api.boltz.exchange/v2';
    session.resetSwapServer();
    return SwapServerEditorContent.show(
      context,
      (sheet) => ListenableBuilder(
        listenable: session,
        builder: (_, _) => SwapServerEditorContent(
          defaultHost: host,
          address: (value: '', onChanged: (_) => session.editSwapServer()),
          invalidAddress: false,
          username: (value: '', onChanged: (_) => session.editSwapServer()),
          password: (value: '', onChanged: (_) => session.editSwapServer()),
          onSave: () => Navigator.pop(sheet),
          onReset: () {
            session.resetSwapServer();
            Navigator.pop(sheet);
          },
          connectionTest: SwapServerTestContent(
            host: host,
            testing: session.swapServerTesting,
            onTest: session.swapServerTesting || session.swapServerEdited
                ? null
                : session.testSwapServer,
            outcome: session.swapServerEdited
                ? null
                : session.swapServerOutcome,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final session = AtlasWalletScope.of(context);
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
      final enabled = session.swapAutoSwap;
      return SwapsSettingsPage(
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'settings-wallet'),
        autoSwap: includeAutoSwap
            ? (
                value: enabled,
                onChanged: (value) => session.swapAutoSwap = value,
              )
            : null,
        autoSwapEditor: includeAutoSwap && enabled
            ? (
                triggerBalanceSats: 150000,
                targetBalanceSats: 50000,
                feePercent: 1.5,
                walletName: 'Secure Bitcoin',
                onTap: () => AtlasLink.follow(
                  context,
                  AtlasNavigationAction.openAutoSwapEditor,
                ),
              )
            : null,
        fallback: (
          value: session.swapFallback,
          onChanged: (value) => session.swapFallback = value,
        ),
        providerOverride: variant == 'dev-mode'
            ? (
                selectedIndex: session.swapRouteOverride,
                onChanged: (index) => session.swapRouteOverride = index,
              )
            : null,
        server: network == BitcoinNetwork.regtest
            ? null
            : (customHost: null, onTap: () => _editServer(context, session)),
        zeroConf: (
          liquid: (
            value: session.swapZeroConfLiquid,
            onChanged: (value) => session.swapZeroConfLiquid = value,
          ),
          bitcoin: (
            value: session.swapZeroConfBitcoin,
            onChanged: (value) => session.swapZeroConfBitcoin = value,
          ),
        ),
        onRecover: () =>
            AtlasLink.follow(context, AtlasNavigationAction.openSwapRestore),
      );
    },
  );
}
