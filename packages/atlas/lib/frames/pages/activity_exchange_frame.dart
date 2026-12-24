import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/activity_filter_fixture.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/activity_history_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:material_ui/material_ui.dart';

class ActivityExchangeFrame extends StatelessWidget {
  const ActivityExchangeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final clock = AtlasWalletScope.of(context).clock;
      final day = DateTime(clock.year, clock.month, clock.day);
      final orders = [
        (
          id: 'atlas-buy',
          buy: true,
          sats: 150000,
          at: day.add(const .new(hours: 15)),
        ),
        (
          id: 'atlas-sell',
          buy: false,
          sats: 200000,
          at: day.add(const .new(hours: 13)),
        ),
      ];
      final selected = activityFilterSelection(variant) ?? const {};
      final visible = [
        for (final order in orders)
          if (selected.isEmpty ||
              selected.contains(
                order.buy
                    ? TransactionHistoryFilterKind.buy
                    : TransactionHistoryFilterKind.sell,
              ))
            order,
      ];
      final rows = <WidgetBuilder>[
        for (final order in visible)
          (context) => activityOrderRow(
            context,
            orderId: order.id,
            buy: order.buy,
            sats: order.sats,
            settledAt: order.at,
            showDivider: order != visible.last,
          ),
      ];
      return TransactionHistoryPage(
        empty: (
          onReceive: () =>
              AtlasLink.follow(context, AtlasNavigationAction.openReceive),
          onBuy: () => AtlasLink.follow(context, AtlasNavigationAction.openBuy),
        ),
        hasActivity: true,
        isFilterActive: selected.isNotEmpty,
        itemsByDay: {if (rows.isNotEmpty) day.millisecondsSinceEpoch: rows},
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onFilter: () =>
            TransactionHistoryFilterSheet.show<TransactionHistoryFilterKind>(
              context: context,
              selected: selected,
              all: .all,
              walletTypes: const {},
              orderTypes: const {
                .all: .all,
                .sell: .sell,
                .buy: .buy,
                .withdraw: .withdraw,
                .pay: .pay,
                .funding: .funding,
                .reward: .reward,
                .refund: .refund,
              },
              onChanged: (selected) =>
                  activityFilterChosen(context, entry.id, selected),
            ),
        onRefresh: simulateAtlasRefresh,
      );
    },
  );
}
