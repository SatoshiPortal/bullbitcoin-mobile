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
        brand: Icon(
          Icons.currency_bitcoin,
          color: context.bull.onPrimary,
          size: 40,
        ),
        settingsIcon: Icon(
          Icons.settings_outlined,
          color: context.bull.onPrimary,
          size: 32,
        ),
        cards: [
          const _OffSwitch('Activate Recurring Buy'),
          const _OffSwitch('Activate Auto-Buy'),
          BullBorderedTile(
            padding: const EdgeInsets.all(BullSpacing.md),
            backgroundColor: context.bull.surface,
            child: InkWell(
              onTap: () {},
              child: const SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Icon(Icons.multiline_chart),
                    Gap(12),
                    Expanded(child: Text('Limit orders')),
                    Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
          ),
        ],
        announcements: const SizedBox.shrink(),
        onRefresh: simulateAtlasRefresh,
        chartVisible: (_) => false,
        onHideChart: (_) {},
        onDeposit: () {},
        onWithdraw: () {},
        onExit: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onOpenSettings: () => AtlasLink.open(context, 'settings-hub'),
      ),
    ),
  );
}

class _OffSwitch extends StatelessWidget {
  final String label;

  const _OffSwitch(this.label);

  @override
  Widget build(BuildContext context) => ListTile(
    title: Row(
      children: [
        Expanded(child: ExcludeSemantics(child: Text(label))),
        MergeSemantics(
          child: Semantics(
            label: label,
            child: BullSwitch(value: false, onChanged: (_) {}),
          ),
        ),
      ],
    ),
  );
}
