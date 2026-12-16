import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/receive_lightning_qr_frame.dart'
    show atlasLiquidRiskDisclosureBody;
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Selected-wallet detail for the same public wallets shown on Wallet Home.
class WalletDetailFrame extends StatefulWidget {
  const WalletDetailFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<WalletDetailFrame> createState() => _WalletDetailFrameState();
}

class _WalletDetailFrameState extends State<WalletDetailFrame> {
  final _display = ValueNotifier((
    hideAmounts: false,
    refreshing: false,
    currency: 'USD',
  ));

  @override
  void dispose() {
    _display.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialParentEntryId: 'home-wallet',
    initialPathParameters: const {'walletId': 'atlas-btc'},
    builder: (context) => ValueListenableBuilder(
      valueListenable: _display,
      builder: (context, display, _) {
        final id = GoRouterState.of(context).pathParameters['walletId'];
        final wallet = demoWallets
            .where((wallet) => wallet.id == id)
            .firstOrNull;
        final liquid = wallet?.liquid ?? false;
        final watchOnly = wallet?.watchOnly ?? false;
        final sats = wallet?.sats;
        return AtlasAmountPreferences(
          hideAmounts: display.hideAmounts,
          currency: display.currency,
          child: WalletDetailPage(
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
              background: AssetImage(
                liquid
                    ? 'assets/backgrounds/bg_instant_wallet.png'
                    : 'assets/backgrounds/bg_secure_wallet.png',
              ),
              isLiquid: liquid,
              signsLocally: !watchOnly,
              watchOnly: watchOnly,
              balanceText: WalletDetailBalanceAmount(balanceSat: sats ?? 0),
              eyeToggle: EyeToggle(
                hideAmounts: display.hideAmounts,
                showLabel: 'Show amounts',
                hideLabel: 'Hide amounts',
                onChanged: (hide) => _setDisplay(hideAmounts: hide),
              ),
              fiatBalance: WalletFiatBalance(
                formattedAmount: sats == null
                    ? null
                    : demoWalletQuote(sats, display.currency),
                hideAmounts: display.hideAmounts,
                tooltip: 'Default fiat currency',
                currency: display.currency,
                currencies: demoWalletCurrencies,
                onCurrencyChanged: (currency) =>
                    _setDisplay(currency: currency),
              ),
              syncingIndicator: WalletHistorySyncIndicator(
                isSyncing: display.refreshing,
              ),
            ),
            coinsEntry: liquid
                ? null
                : (_) => CoinsEntryCard(
                    label: 'Coins',
                    subtitle: CoinsEntrySubtitleText(
                      count: watchOnly ? '1 UTXO' : '3 UTXOs',
                      frozenSat: watchOnly ? BigInt.zero : BigInt.from(18000),
                      frozenPrefix: '',
                      frozenSuffix: ' frozen',
                    ),
                    onOpen: () => context.push(
                      AtlasLink.locationOf('accounts-coins'),
                      extra: id,
                    ),
                  ),
            liquidDisclosure: (_) => const WalletLiquidDisclosure(
              label: 'These funds are Liquid L-BTC (not BTC). Learn more.',
              semanticLabel: 'Open Liquid Bitcoin risk disclosure',
              title: 'Instant Payments Wallet Liquid Bitcoin Risk Disclosure',
              body: atlasLiquidRiskDisclosureBody,
              closeLabel: 'Close',
            ),
            history: (_) => WalletDetailHistory<int>(
              itemsByDay: {
                if (sats != null)
                  DateTime(2026, 12, 15).millisecondsSinceEpoch: [sats],
              },
              itemBuilder: (context, amount) => TransactionHistoryRow(
                TransactionHistoryRowData(
                  key: ValueKey(id),
                  direction: .incoming,
                  signedSats: amount,
                  networkLabel: liquid ? 'Liquid' : 'Bitcoin',
                  networkColor: liquid
                      ? context.bull.tertiary
                      : context.bull.onTertiary,
                  status: const TransactionHistoryStatusData(
                    'Dec 15, 2026',
                    icon: Icons.check_circle,
                    stateLabel: 'Confirmed',
                  ),
                  onTap: () => AtlasLink.open(
                    context,
                    'activity-transaction',
                    pathParameters: {'txId': 'wallet-funding-${id ?? 'demo'}'},
                  ),
                ),
              ),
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
            onReceive: wallet == null
                ? null
                : () => AtlasLink.open(
                    context,
                    liquid ? 'receive-liquid' : 'receive-bitcoin',
                  ),
            onSend: wallet == null || watchOnly
                ? null
                : () => AtlasLink.open(context, 'send-payment'),
          ),
        );
      },
    ),
  );

  void _setDisplay({bool? hideAmounts, bool? refreshing, String? currency}) {
    final previous = _display.value;
    _display.value = (
      hideAmounts: hideAmounts ?? previous.hideAmounts,
      refreshing: refreshing ?? previous.refreshing,
      currency: currency ?? previous.currency,
    );
  }

  Future<void> _refresh() async {
    _setDisplay(refreshing: true);
    await simulateAtlasRefresh();
    if (mounted) _setDisplay(refreshing: false);
  }
}
