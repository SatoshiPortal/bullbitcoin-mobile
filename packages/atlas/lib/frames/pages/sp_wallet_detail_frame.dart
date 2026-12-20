import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone, bullTimeAgo;
import 'package:bull_ui/pages.dart';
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
  final payments = spDemoScannedPayments(hasScanned: display.silentHasScanned);
  final balance = payments.fold(0, (total, payment) => total + payment.sats);
  const verifyingGroup = 8640000000000000 - 1;
  final history = <int, List<SpActivityRow>>{};
  for (final payment in payments) {
    final date = spDemoPaymentDate(payment, display.clock);
    final day = date == null
        ? verifyingGroup
        : DateUtils.dateOnly(date).millisecondsSinceEpoch;
    (history[day] ??= []).add((
      id: payment.id,
      build: (context) => spActivityItem(
        context,
        id: payment.id,
        title: 'Received',
        provenance: 'Silent Payment',
        direction: TransactionHistoryDirection.incoming,
        sats: payment.sats,
        status: TransactionHistoryStatusData(
          date == null
              ? 'Verifying'
              : '${bullTimeAgo(context, date, clock: display.clock)} (Verifying)',
        ),
        onOpenValidation: () =>
            AtlasLink.open(context, 'tools-sp-header-validation'),
        onTap: () => AtlasLink.open(
          context,
          'tools-sp-transaction',
          queryParameters: {'payment': payment.id},
        ),
      ),
    ));
  }
  return SpWalletDetailPage(
    copy: const (
      title: 'Silent Payment Wallet',
      settings: 'Silent Payments Wallet Settings',
      coins: 'Coins',
      receive: 'Receive',
      send: 'Send',
      empty: 'Tap Scan to look for incoming silent payments',
      loading: 'Loading transactions…',
      pending: 'Pending',
      today: 'Today',
      yesterday: 'Yesterday',
    ),
    balance: SilentWalletBalance(
      balanceSat: balance,
      fiatBalance: WalletFiatBalance(
        formattedAmount: demoWalletQuoteAmount(balance, display.currency),
        hideAmounts: display.hideAmounts,
        tooltip: 'Default fiat currency',
        currency: display.currency,
        currencies: demoWalletCurrencies,
        onCurrencyChanged: (currency) => display.currency = currency,
        fieldManual: true,
      ),
    ),
    isLoading: false,
    // The Atlas keeps its headers syncing, so the line shows the scan state
    // that leads to the scanner; Verifying payments open header validation.
    status: (
      label: display.silentHasScanned ? 'Scan behind' : 'Scan needed',
      tone: BullStatusTone.warning,
      onTap: () => AtlasLink.open(context, 'tools-sp-scan'),
    ),
    scanNudge: display.silentHasScanned && !display.silentAutoScan
        ? SpScanNudgeCard(
            description:
                'Last scanned ${bullTimeAgo(context, display.clock.subtract(spDemoScanAge), clock: display.clock)}',
            scanLabel: 'Scan',
            // The Atlas has no live scanner.
            onScan: () {},
          )
        : null,
    historyByDay: history,
    dayLabel: (key) => key == verifyingGroup ? 'Verifying' : null,
    onRefresh: simulateAtlasRefresh,
    onBack: () => context.go(AtlasLink.locationOf('home-wallet')),
    onSettings: () => AtlasLink.open(context, 'tools-sp-settings'),
    onCoins: () => AtlasLink.open(context, 'tools-sp-coins'),
    onScan: () => AtlasLink.open(context, 'tools-sp-scan'),
    onReceive: () => AtlasLink.open(context, 'tools-sp-receive'),
    onSend: () => AtlasLink.follow(
      context,
      AtlasNavigationAction.openSilentSend,
      extra: const SendRouteArgs<DemoWallet>.sp(),
    ),
  );
}
