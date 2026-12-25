import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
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
        OverviewLocalizations,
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
class WalletDetailFrame extends StatelessWidget {
  const WalletDetailFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'home-wallet',
    initialPathParameters: const {'walletId': 'atlas-btc'},
    builder: (context) {
      final copy = OverviewLocalizations.of(context);
      final refreshing =
          AtlasFixtureVariants.of(context, entry.id) == 'syncing';
      final id = GoRouterState.of(context).pathParameters['walletId'];
      final wallet = localizedDemoWallets(copy)
          .where((wallet) => wallet.id == id)
          .firstOrNull;
      final receiveWallet = wallet == null
          ? null
          : ReceiveEntryWallet.selected(wallet);
      final display = AtlasWalletScope.of(context);
      final liquid = wallet?.liquid ?? false;
      final watchOnly = wallet?.watchOnly ?? false;
      final sats = wallet?.sats;
      final coins = demoCoins[id] ?? const <DemoCoin>[];
      final frozen = demoFrozenBalance(
        id,
        (coinId) => id != null && display.isFrozen(id, coinId),
      );
      const amountMarker = '|amount|';
      final frozenCopy = copy
          .walletCoinsEntryFrozen(amountMarker)
          .split(amountMarker);
      return WalletDetailPage(
        syncingIndicator: WalletHistorySyncIndicator(
          isSyncing: refreshing,
          label: copy.transactionListLoadingTransactions,
        ),
        wallet: (
          name: wallet?.title ?? '',
          balanceSat: sats,
          isLoading: false,
          isLiquid: liquid,
          watchOnly: watchOnly,
        ),
        onSettings: wallet == null
            ? null
            : () => AtlasLink.open(
                context,
                'accounts-settings-wallet',
                pathParameters: {'walletId': wallet.id},
              ),
        onRefresh: (_) async {
          AtlasFixtureVariants.select(context, entry.id, 'syncing');
          await simulateAtlasRefresh();
          if (context.mounted) {
            AtlasFixtureVariants.select(context, entry.id, 'ready');
          }
        },
        balanceCard: (_) => WalletDetailBalanceCard(
          balanceText: WalletDetailBalanceAmount(balanceSat: sats ?? 0),
          identityLabel: watchOnly ? copy.walletTypeWatchOnly : null,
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
                label: copy.walletButtonCoins,
                subtitle: CoinsEntrySubtitleText(
                  count: copy.coinsSummaryCoinsCount(coins.length),
                  frozenSat: BigInt.from(frozen),
                  frozenPrefix: frozenCopy.first,
                  frozenSuffix: frozenCopy.last,
                ),
                onOpen: () => context.push(
                  AtlasLink.locationOf('accounts-coins'),
                  extra: wallet.id,
                ),
              ),
        liquidDisclosure: (_) => const WalletLiquidDisclosure(),
        history: (_) => WalletDetailHistory<DemoTransaction>(
          itemsByDay: groupDemoTransactions(
            display.transactions.where((tx) => tx.walletId == id),
            display.clock,
          ),
          itemBuilder: (context, tx) {
            final data = demoTransactionRow(context, tx, display.clock);
            return TransactionHistoryRow(
              data,
              title: tx.sats < 0 ? copy.txDetailsSent : copy.txDetailsReceived,
              subtitle: switch (tx.confirmedAt) {
                final date? => bullDateAndTime(context, date),
                null => null,
              },
            );
          },
          loadingMessage: copy.transactionListLoadingTransactions,
          pendingLabel: copy.transactionListPending,
          todayLabel: copy.transactionListToday,
          yesterdayLabel: copy.transactionListYesterday,
          emptyMessage: copy.transactionListNoTransactions,
          header: null,
          errorMessage: null,
        ),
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
  );
}
