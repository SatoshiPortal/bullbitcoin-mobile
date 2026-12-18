import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:material_ui/material_ui.dart';

class ExchangeDashboardFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeDashboardFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => Scaffold(
      body: ExchangeDashboardPage(
        depositButton: 'Deposit',
        withdrawButton: 'Withdraw',
        accountLabel: 'Exchange account',

        top: ExchangeDashboardTop(
          label: 'Exchange balance',
          amount: '120,504.84',
          currencyCode: 'CAD',
          others: const ['EUR 317', 'MXN 8,862', 'USD 45', '+2'],
          chart: const SizedBox.shrink(),
          showChart: false,
          actions: WalletShortcutsCard(
            actions: [
              for (final (label, icon) in const [
                ('Buy', BullIcons.addCircleOutline),
                ('Sell', BullIcons.sell),
                ('Pay', BullIcons.receiptLong),
              ])
                (
                  label: label,
                  semanticLabel: label,
                  icon: icon,
                  disabled: false,
                  badgeCount: 0,
                  onPressed: () {},
                ),
            ],
            moreLabel: 'More',
            showMore: true,
            loading: false,
            moreBadgeCount: 0,
            onMore: () {},
            onCustomize: () {},
          ),
        ),
        rows: [
          ExchangeDashboardToggleTile(
            label: 'Recurring buy',
            icon: Icons.repeat,
            value: false,
            onChanged: (_) => AtlasLink.open(context, 'exchange-dca'),
          ),
          ExchangeDashboardToggleTile(
            label: 'Auto-buy',
            icon: Icons.bolt,
            caption: 'Buys each time you deposit',
            value: false,
            onChanged: (_) => AtlasLink.open(context, 'exchange-auto-buy'),
          ),
          ExchangeLimitOrdersRow(
            title: 'Limit orders',
            caption: 'None open',
            onTap: () => AtlasLink.open(context, 'exchange-limit-create'),
          ),
        ],
        announcements: const SizedBox.shrink(),
        onRefresh: simulateAtlasRefresh,
        chartVisible: (_) => false,
        onHideChart: (_) {},
        onDeposit: () {},
        onWithdraw: () {},
        onExit: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onOpenSettings: () => AtlasLink.open(
          context,
          'settings-hub',
          queryParameters: const {'accountReady': 'true'},
        ),
      ),
    ),
  );
}
