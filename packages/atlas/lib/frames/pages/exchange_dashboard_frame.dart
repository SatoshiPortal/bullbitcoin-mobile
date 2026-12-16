import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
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
        settingsScreenTitle: 'Settings',

        top: ExchangeDashboardTop(
          balances: const ['250.00 CAD', '0.00125000 BTC'],
          chart: const SizedBox.shrink(),
          showChart: false,
          actions: BullQuickActionBar(
            children: [
              BullQuickAction(label: 'Buy', icon: Icons.add, onPressed: () {}),
              BullQuickAction(
                label: 'Sell',
                icon: Icons.remove,
                onPressed: () {},
              ),
              BullQuickAction(
                label: 'Pay',
                icon: Icons.payments_outlined,
                onPressed: () {},
              ),
              BullQuickAction(
                label: 'More',
                icon: Icons.more_horiz,
                outlined: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
        cards: [
          ExchangeDashboardToggleTile(
            label: 'Activate Recurring Buy',
            value: false,
            onChanged: (_) => AtlasLink.open(context, 'exchange-dca'),
          ),
          ExchangeDashboardToggleTile(
            label: 'Activate Auto-Buy',
            value: false,
            onChanged: (_) => AtlasLink.open(context, 'exchange-auto-buy'),
          ),
          ExchangeLimitOrdersCard.empty(
            title: 'Limit orders',
            onCreate: () => AtlasLink.open(context, 'exchange-limit-create'),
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
