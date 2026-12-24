import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatBalance;
import 'package:overview_pages/overview_pages.dart'
    show
        HomeElectrumWarning,
        HomeWarningCarousel,
        HomeWarningDestination,
        OverviewLocalizations,
        WalletCardKind,
        WalletCardList,
        WalletHomeAppBar,
        WalletHomePage,
        WalletHomeScaffold,
        WalletHomeTopSection,
        WalletPaymentActions;
import 'package:shortcuts_pages/shortcuts_pages.dart'
    show
        ShortcutsLocalizations,
        WalletShortcut,
        WalletShortcutsCard,
        WalletShortcutsMoreSheet;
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
      final copy = OverviewLocalizations.of(context);
      final shortcuts = ShortcutsLocalizations.of(context);
      final wallets = localizedDemoWallets(copy);
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final warning = switch (variant) {
        'bitcoin-offline' => HomeElectrumWarning.bitcoin,
        'liquid-offline' => HomeElectrumWarning.liquid,
        'servers-offline' => HomeElectrumWarning.both,
        _ => null,
      };
      const total = demoWalletTotalSats;
      return WalletHomeScaffold(
        appBar: WalletHomeAppBar(
          onOpenSettings: () => AtlasLink.open(context, 'settings-hub'),
          logoActivation: (
            label: copy.onboardingBullBitcoin,
            onActivated: () {},
          ),
        ),
        body: WalletHomePage(
          waitForRefresh: () async {},
          onRefresh: simulateAtlasRefresh,
          headerBackgroundHeight: WalletHomeTopSection.minBackgroundHeight,
          header: WalletHomeTopSection(
            actions: WalletShortcutsCard(
              actions: [
                _link(
                  context,
                  shortcuts.history,
                  BullIcons.history,
                  'activity-list',
                ),
                // `Shortcut.transfer` is displayed as “Swap” in English.
                _link(
                  context,
                  shortcuts.transfer,
                  BullIcons.swapHoriz,
                  'move-swap',
                ),
                _link(
                  context,
                  shortcuts.support,
                  BullIcons.supportAgent,
                  'exchange-support-chat',
                ),
              ],
              showMore: true,
              loading: false,
              moreBadgeCount: 0,
              onMore: () => _showMore(context, display),
              onCustomize: () => _customize(context),
            ),
            totalSat: total,
            isLoading: false,
            hideAmounts: display.hideAmounts,
            fiat: WalletFiatBalance(
              formattedAmount: demoWalletQuoteAmount(total, display.currency),
              hideAmounts: display.hideAmounts,
              currency: display.currency,
              currencies: demoWalletCurrencies,
              onCurrencyChanged: (currency) => display.currency = currency,
              fieldManual: true,
            ),
          ),
          warnings: HomeWarningCarousel(
            network: [
              if (warning != null)
                HomeWarningCarousel.electrumWarning(context, warning),
            ],
            swap: null,
            load: variant == 'unavailable'
                ? HomeWarningCarousel.walletLoadWarning(context)
                : null,
            backup: null,
            onOpen: (destination) {
              if (destination == HomeWarningDestination.electrum) {
                AtlasLink.open(context, 'settings-electrum');
              }
            },
          ),
          wallets: WalletCardList(
            unavailableLabel: copy.walletLoadFailed,
            rows: [
              for (final wallet in wallets)
                (
                  kind: wallet.watchOnly
                      ? WalletCardKind.device
                      : wallet.liquid
                      ? WalletCardKind.liquid
                      : WalletCardKind.bitcoin,
                  title: wallet.title,
                  description: wallet.watchOnly ? wallet.description : null,
                  balanceSat: wallet.sats,
                  isSyncing: false,
                ),
            ],
            onSelectWallet: (index) => AtlasLink.open(
              context,
              'accounts-wallet',
              pathParameters: {'walletId': wallets[index].id},
            ),
          ),
          bottomActions: WalletPaymentActions(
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
          final shortcuts = ShortcutsLocalizations.of(sheetContext);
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
            actions: [
              link(shortcuts.pay, BullIcons.receiptLong, 'exchange-pay'),
              link(
                shortcuts.quickActionTrade,
                BullIcons.candlestickChart,
                'exchange-dashboard',
              ),
              _action(
                display.hideAmounts ? shortcuts.show : shortcuts.hide,
                BullIcons.currencyBitcoin,
                () => Navigator.pop(
                  sheetContext,
                  () => display.hideAmounts = !display.hideAmounts,
                ),
                semanticLabel: display.hideAmounts
                    ? shortcuts.showAmounts
                    : shortcuts.hideAmounts,
              ),
              link(shortcuts.map, BullIcons.map, 'tools-map'),
            ],
            captions: [shortcuts.payCaption, shortcuts.exchangeCaption],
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
