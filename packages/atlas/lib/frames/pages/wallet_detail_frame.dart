import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:bull_ui/bull_ui.dart' show bullDateAndTime;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatBalance;
import 'package:coins_pages/coins_pages.dart'
    show CoinsEntryCard, CoinsEntrySubtitleText;
import 'package:overview_pages/overview_pages.dart'
    show
        WalletDetailBalanceAmount,
        WalletDetailBalanceCard,
        WalletDetailPage,
        WalletEmptySlot,
        WalletLiquidDisclosure;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionHistoryRow, WalletDetailHistory, WalletHistorySyncIndicator;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show SendRouteArgs;

/// Selected-wallet detail for the same public wallets shown on Wallet Home.
class WalletDetailFrame extends StatefulWidget {
  const WalletDetailFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<WalletDetailFrame> createState() => _WalletDetailFrameState();
}

class _WalletDetailFrameState extends State<WalletDetailFrame> {
  final _refreshing = ValueNotifier(false);

  @override
  void dispose() {
    _refreshing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialParentEntryId: 'home-wallet',
    initialPathParameters: const {'walletId': 'atlas-btc'},
    builder: (context) => ValueListenableBuilder(
      valueListenable: _refreshing,
      builder: (context, refreshing, _) {
        final id = GoRouterState.of(context).pathParameters['walletId'];
        final wallet = demoWallet(id);
        final receiveWallet = wallet == null
            ? null
            : ReceiveEntryWallet.selected(wallet);
        final display = AtlasWalletScope.of(context);
        final liquid = wallet?.liquid ?? false;
        final watchOnly = wallet?.watchOnly ?? false;
        final sats = wallet?.sats;
        final coins = demoCoins[id] ?? const <DemoCoin>[];
        final frozen = coins.fold(
          0,
          (sum, coin) => id != null && display.isFrozen(id, coin.id)
              ? sum + coin.sats
              : sum,
        );
        return WalletDetailPage(
          syncingIndicator: WalletHistorySyncIndicator(
            isSyncing: refreshing,
            label: 'Loading transactions…',
          ),
          wallet: (
            name: wallet?.title ?? '',
            balanceSat: sats,
            isLoading: false,
            isLiquid: liquid,
            watchOnly: watchOnly,
          ),
          unavailableMessage: demoWalletUnavailable,
          settingsTooltip: 'Wallet Settings',
          onSettings: wallet == null
              ? null
              : () => AtlasLink.open(
                  context,
                  'accounts-settings-wallet',
                  pathParameters: {'walletId': wallet.id},
                ),
          onRefresh: (_) => _refresh(),
          balanceCard: (_) => WalletDetailBalanceCard(
            balanceText: WalletDetailBalanceAmount(balanceSat: sats ?? 0),
            identityLabel: watchOnly ? 'Watch-Only' : null,
            fiatBalance: WalletFiatBalance(
              fieldManual: true,
              formattedAmount: sats == null
                  ? null
                  : demoWalletQuoteAmount(sats, display.currency),
              hideAmounts: display.hideAmounts,
              currency: display.currency,
              currencies: demoWalletCurrencies,
              onCurrencyChanged: (currency) => display.currency = currency,
            ),
          ),
          consolidation: (_) => const WalletEmptySlot(),
          coinsEntry: (_) => liquid || wallet == null
              ? const WalletEmptySlot()
              : CoinsEntryCard(
                  label: 'Manage coins',
                  subtitle: CoinsEntrySubtitleText(
                    count: coins.length == 1
                        ? '1 coin'
                        : '${coins.length} coins',
                    frozenSat: BigInt.from(frozen),
                    frozenPrefix: '',
                    frozenSuffix: ' frozen',
                  ),
                  onOpen: () => context.push(
                    AtlasLink.locationOf('accounts-coins'),
                    extra: wallet.id,
                  ),
                ),
          liquidDisclosure: (_) => const WalletLiquidDisclosure(
            label: 'For spending. Keep savings in Bitcoin.',
            whyLabel: 'Why?',
          ),
          history: (_) => WalletDetailHistory<DemoTransaction>(
            itemsByDay: groupDemoTransactions(
              display.transactions.where((tx) => tx.walletId == id),
              display.clock,
            ),
            itemBuilder: (context, tx) {
              final data = demoTransactionRow(context, tx, display.clock);
              return TransactionHistoryRow(
                data,
                title: tx.sats < 0 ? 'Sent' : 'Received',
                subtitle: switch (tx.confirmedAt) {
                  final date? => bullDateAndTime(context, date),
                  null => null,
                },
              );
            },
            loadingMessage: 'Loading transactions…',
            pendingLabel: 'Pending',
            todayLabel: 'Today',
            yesterdayLabel: 'Yesterday',
            emptyMessage: 'No transactions yet.',
            header: null,
            errorMessage: null,
          ),
          receiveLabel: 'Receive',
          sendLabel: 'Send',
          onReceive: receiveWallet == null
              ? null
              : () => context.push(
                  AtlasLink.locationOf(receiveWallet.defaultEntry),
                  extra: receiveWallet,
                ),
          onSend: wallet == null || watchOnly
              ? null
              : () => AtlasLink.follow(
                  context,
                  AtlasNavigationAction.openSend,
                  extra: SendRouteArgs(wallet: wallet),
                ),
        );
      },
    ),
  );

  Future<void> _refresh() async {
    _refreshing.value = true;
    await simulateAtlasRefresh();
    if (mounted) _refreshing.value = false;
  }
}
