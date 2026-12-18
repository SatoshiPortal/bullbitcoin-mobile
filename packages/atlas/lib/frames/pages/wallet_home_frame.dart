import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show SendRouteArgs;

/// Wallet Home with the default action order and public fixture balances.
class WalletHomeFrame extends StatelessWidget {
  const WalletHomeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final display = AtlasWalletScope.of(context);
      final total = demoWallets.fold(0, (sum, wallet) => sum + wallet.sats);
      return WalletHomeScaffold(
        appBar: WalletHomeAppBar(
          settingsTooltip: 'Settings',
          onOpenSettings: () => AtlasLink.open(context, 'settings-hub'),
          logoActivation: (label: 'Bull Bitcoin', onActivated: () {}),
        ),
        body: WalletHomePage(
          waitForRefresh: () async {},
          onRefresh: simulateAtlasRefresh,
          headerBackgroundHeight: WalletHomeTopSection.minBackgroundHeight,
          header: WalletHomeTopSection(
            actions: WalletShortcutsCard(
              actions: [
                _link(context, 'History', BullIcons.history, 'activity-list'),
                // `Shortcut.transfer` is displayed as “Swap” in English.
                _link(context, 'Swap', BullIcons.swapHoriz, 'move-swap'),
                _link(
                  context,
                  'Support',
                  BullIcons.supportAgent,
                  'exchange-support-chat',
                ),
              ],
              moreLabel: 'More',
              showMore: true,
              loading: false,
              moreBadgeCount: 0,
              onMore: () => _showMore(context, display),
              onCustomize: () => _customize(context),
            ),
            background: const AssetImage('assets/backgrounds/bg-red.png'),
            totalSat: total,
            isLoading: false,
            hideAmounts: display.hideAmounts,
            fiat: WalletFiatBalance(
              formattedAmount: demoWalletQuote(total, display.currency),
              hideAmounts: display.hideAmounts,
              tooltip: 'Default fiat currency',
              currency: display.currency,
              currencies: demoWalletCurrencies,
              onCurrencyChanged: (currency) => display.currency = currency,
            ),
            showChart: false,
            chart: const WalletEmptySlot(),
            onCloseChart: () {},
            closeChartLabel: MaterialLocalizations.of(context)
                .backButtonTooltip,
          ),
          wallets: WalletCardList(
            unavailableLabel: demoWalletUnavailable,
            rows: [
              for (final wallet in demoWallets)
                (
                  tagColor: wallet.watchOnly
                      ? context.appColors.secondary
                      : wallet.liquid
                      ? context.appColors.tertiary
                      : context.appColors.onTertiary,
                  title: wallet.title,
                  description: wallet.description,
                  balanceSat: wallet.sats,
                  isSyncing: false,
                  fiat: (_, style, color) => WalletFiatAmount(
                    formattedAmount: demoWalletQuote(
                      wallet.sats,
                      display.currency,
                    ),
                    hideAmounts: display.hideAmounts,
                    style: style,
                    color: color,
                  ),
                ),
            ],
            onSelectWallet: (index) => AtlasLink.open(
              context,
              'accounts-wallet',
              pathParameters: {'walletId': demoWallets[index].id},
            ),
          ),
          bottomActions: WalletPaymentActions(
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: () => context.push(
              AtlasLink.locationOf('receive-bitcoin'),
              extra: ReceiveEntryWallet.home,
            ),
            onSend: () => AtlasLink.follow(
              context,
              AtlasNavigationAction.openSend,
              extra: const SendRouteArgs<DemoWallet>(),
            ),
          ),
        ),
      );
    },
  );

  void _customize(BuildContext context) =>
      AtlasLink.open(context, 'settings-shortcuts');

  Future<void> _showMore(
    BuildContext context,
    AtlasWalletSession display,
  ) async {
    final action = await WalletShortcutsMoreSheet.show<VoidCallback>(
      context: context,
      child: Builder(
        builder: (sheetContext) {
          WalletShortcut link(
            String label,
            IconData icon,
            String entry, {
            String? semanticLabel,
          }) => _action(
            label,
            icon,
            () => Navigator.pop(
              sheetContext,
              () => AtlasLink.open(context, entry),
            ),
            semanticLabel: semanticLabel,
          );

          return WalletShortcutsMoreSheet(
            title: 'More',
            editLabel: 'Edit',
            closeLabel: 'Close',
            actions: [
              link('Pay', BullIcons.receiptLong, 'exchange-pay'),
              link(
                'Exchange',
                BullIcons.candlestickChart,
                'exchange-dashboard',
              ),
              _action(
                display.hideAmounts ? 'Show' : 'Hide',
                BullIcons.currencyBitcoin,
                () => Navigator.pop(
                  sheetContext,
                  () => display.hideAmounts = !display.hideAmounts,
                ),
                semanticLabel: display.hideAmounts
                    ? 'Show amounts'
                    : 'Hide amounts',
              ),
              link(
                'Price',
                BullIcons.showChart,
                'tools-price-history',
                semanticLabel: 'Price history',
              ),
              link('Map', BullIcons.map, 'tools-map'),
            ],
            onEdit: () =>
                Navigator.pop(sheetContext, () => _customize(context)),
            onClose: () => Navigator.pop(sheetContext),
            footer: null,
          );
        },
      ),
    );
    if (context.mounted) action?.call();
  }

  WalletShortcut _link(
    BuildContext context,
    String label,
    IconData icon,
    String entry,
  ) => _action(label, icon, () => AtlasLink.open(context, entry));

  WalletShortcut _action(
    String label,
    IconData icon,
    VoidCallback onPressed, {
    String? semanticLabel,
  }) => (
    label: label,
    semanticLabel: semanticLabel ?? label,
    icon: icon,
    disabled: false,
    badgeCount: 0,
    onPressed: onPressed,
  );
}
