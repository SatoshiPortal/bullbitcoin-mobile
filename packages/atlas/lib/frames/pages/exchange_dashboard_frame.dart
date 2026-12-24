import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeDashboardPage,
        ExchangeDashboardToggleTile,
        ExchangeDashboardTop,
        ExchangeLimitOrdersRow,
        ExchangeLocalizations;
import 'package:shortcuts_pages/shortcuts_pages.dart' show WalletShortcutsCard;
import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:material_ui/material_ui.dart';

class ExchangeDashboardFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeDashboardFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      return ExchangeDashboardPage(
        top: ExchangeDashboardTop(
          amount: 120504.84,
          currencyCode: 'CAD',
          others: const ['EUR 317', 'MXN 8,862', 'USD 45', '+2'],
          actions: WalletShortcutsCard(
            actions: [
              for (final (label, icon, route) in [
                (
                  loc.exchangeBuyTitle,
                  BullIcons.currencyBitcoin,
                  'exchange-buy',
                ),
                (
                  loc.exchangeSellTitle,
                  BullIcons.paymentsOutlined,
                  'exchange-sell',
                ),
                (loc.payTitle, BullIcons.receiptLong, 'exchange-pay'),
              ])
                (
                  label: label,
                  semanticLabel: label,
                  icon: icon,
                  disabled: false,
                  badgeCount: 0,
                  onPressed: () => AtlasLink.open(context, route),
                ),
            ],
            showMore: true,
            loading: false,
            moreBadgeCount: 0,
            onMore: () {},
            onCustomize: () {},
          ),
        ),
        rows: [
          ExchangeDashboardToggleTile(
            label: loc.exchangeRecurringBuyTitle,
            icon: Icons.repeat,
            value: false,
            onChanged: (_) => AtlasLink.open(context, 'exchange-dca'),
          ),
          ExchangeDashboardToggleTile(
            label: loc.autoBuyTitle,
            icon: Icons.bolt,
            caption: loc.autoBuyHomeCaption,
            value: false,
            onChanged: (_) => AtlasLink.open(context, 'exchange-auto-buy'),
          ),
          ExchangeLimitOrdersRow(
            title: loc.limitOrdersTitle,
            caption: loc.limitOrdersNoneOpen,
            onTap: () => AtlasLink.open(context, 'exchange-limit-create'),
          ),
        ],
        onRefresh: simulateAtlasRefresh,
        onDeposit: () => AtlasLink.open(context, 'exchange-fund'),
        onWithdraw: () => AtlasLink.open(context, 'exchange-withdraw'),
        onExit: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onOpenSettings: () => AtlasLink.open(
          context,
          'settings-hub',
          queryParameters: const {'accountReady': 'true'},
        ),
      );
    },
  );
}
