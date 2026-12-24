import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatBalance;
import 'package:silent_pages/silent_pages.dart'
    show
        SilentWalletBalance,
        SpHeaderValidationDisplay,
        SpScanNudgeCard,
        SpWalletDetailPage,
        SpWalletHeroHeaderStatus,
        SpWalletHeroScanStatus,
        SpWalletScanStatusDisplay;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show SendRouteArgs;

class SpWalletDetailFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpWalletDetailFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _wallet);
}

Widget _wallet(BuildContext context) {
  final display = AtlasWalletScope.of(context);
  final balance = spDemoBalance(hasScanned: display.silentHasScanned);
  return SpWalletDetailPage(
    balance: SilentWalletBalance(
      balanceSat: balance,
      fiatBalance: WalletFiatBalance(
        formattedAmount: demoWalletQuoteAmount(balance, display.currency),
        hideAmounts: display.hideAmounts,
        currency: display.currency,
        currencies: demoWalletCurrencies,
        onCurrencyChanged: (currency) => display.currency = currency,
        fieldManual: true,
      ),
    ),
    isLoading: false,
    // Matches SpWalletDetailView priority: a required first scan leads, then
    // active header validation leads before scan-behind status.
    status: display.silentHasScanned
        ? const SpWalletHeroHeaderStatus(
            SpHeaderValidationDisplay.syncingHeaders,
          )
        : const SpWalletHeroScanStatus(SpWalletScanStatusDisplay.scanRequired),
    scanNudge: display.silentHasScanned && !display.silentAutoScan
        ? SpScanNudgeCard(
            lastScannedAt: display.clock.subtract(spDemoScanAge),
            clock: display.clock,
            // The Atlas has no live scanner.
            onScan: () {},
          )
        : null,
    historyByDay: spDemoHistoryByDay(
      hasScanned: display.silentHasScanned,
      clock: display.clock,
      onOpenPayment: (id) => AtlasLink.open(
        context,
        'tools-sp-transaction',
        queryParameters: {'payment': id},
      ),
    ),
    verifyingGroupKey: spDemoVerifyingGroupKey,
    clock: display.clock,
    onRefresh: simulateAtlasRefresh,
    onBack: () => context.go(AtlasLink.locationOf('home-wallet')),
    onSettings: () =>
        AtlasLink.follow(context, AtlasNavigationAction.openSpSettings),
    onCoins: () => AtlasLink.follow(context, AtlasNavigationAction.openSpCoins),
    onScan: () => AtlasLink.follow(context, AtlasNavigationAction.openSpScan),
    onHeaderValidation: () =>
        AtlasLink.follow(context, AtlasNavigationAction.openSpHeaderValidation),
    onReceive: () =>
        AtlasLink.follow(context, AtlasNavigationAction.openSpReceive),
    onSend: () => AtlasLink.follow(
      context,
      AtlasNavigationAction.openSilentSend,
      extra: const SendRouteArgs<DemoWallet>.sp(),
    ),
  );
}
