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
import 'package:shortcuts_pages/shortcuts_pages.dart'
    show ExchangeShortcutsCard;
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
          others: const [
            (currencyCode: 'EUR', amount: 317),
            (currencyCode: 'MXN', amount: 8862),
            (currencyCode: 'USD', amount: 45),
          ],
          moreCount: 2,
          onBalance: (_) {},
          onMore: () {},
          actions: ExchangeShortcutsCard(
            onBuy: () => AtlasLink.open(context, 'exchange-buy'),
            onSell: () => AtlasLink.open(context, 'exchange-sell'),
            onPay: () => AtlasLink.open(context, 'exchange-pay'),
            onActivity: () => AtlasLink.open(context, 'activity-list'),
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
        onOpenSettings: () => AtlasLink.open(context, 'exchange-account'),
      );
    },
  );
}
