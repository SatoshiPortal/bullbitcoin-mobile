import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/activity_filter_fixture.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/activity_history_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:atlas/viewer/atlas_after_first_frame.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:material_ui/material_ui.dart';

class TransactionHistoryFrame extends StatelessWidget {
  final AtlasEntry entry;
  final Future<void> Function(BuildContext)? openExportOnMount;

  /// The fixture id whose variants drive the list: the entry's own unless
  /// another screen's variants already take its id.
  final String? variantId;

  const TransactionHistoryFrame({
    required this.entry,
    super.key,
    this.openExportOnMount,
    this.variantId,
  });

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final id = variantId ?? entry.id;
      final variant = AtlasFixtureVariants.of(context, id);
      final session = AtlasWalletScope.of(context);
      final loading = variant == 'loading';
      final selected = activityFilterSelection(variant) ?? const {};
      final byDay = groupDemoTransactions(
        session.transactions.where(
          (tx) =>
              variant != 'empty' &&
              (selected.isEmpty ||
                  (selected.contains(TransactionHistoryFilterKind.send) &&
                      tx.sats < 0) ||
                  (selected.contains(TransactionHistoryFilterKind.receive) &&
                      tx.sats > 0)),
        ),
        session.clock,
      );
      return AtlasAfterFirstFrame(
        onFirstFrame: openExportOnMount == null
            ? null
            : (context) => openExportOnMount?.call(context),
        child: TransactionHistoryPage(
          empty: (
            onReceive: () =>
                AtlasLink.follow(context, AtlasNavigationAction.openReceive),
            onBuy: () =>
                AtlasLink.follow(context, AtlasNavigationAction.openBuy),
          ),
          hasActivity: variant != 'empty' && !loading,
          isFilterActive: !loading && selected.isNotEmpty,
          itemsByDay: loading
              ? null
              : {
                  for (final day in byDay.entries)
                    day.key: [
                      for (final tx in day.value)
                        (context) => activityWalletRow(
                          context,
                          tx,
                          showDivider: tx != day.value.last,
                        ),
                    ],
                },
          onBack: () => AtlasLink.back(
            context,
            fallbackEntryId: openExportOnMount == null
                ? 'home-wallet'
                : 'backup-settings',
          ),
          onFilter: () =>
              TransactionHistoryFilterSheet.show<TransactionHistoryFilterKind>(
                context: context,
                selected: selected,
                all: .all,
                walletTypes: const {
                  .all: .all,
                  .send: .send,
                  .receive: .receive,
                  .transfer: .transfer,
                  .payjoin: .payjoin,
                },
                orderTypes: const {
                  .sell: .sell,
                  .buy: .buy,
                  .withdraw: .withdraw,
                  .pay: .pay,
                  .funding: .funding,
                  .reward: .reward,
                  .refund: .refund,
                },
                onChanged: (selected) =>
                    activityFilterChosen(context, id, selected),
              ),
          onRefresh: simulateAtlasRefresh,
        ),
      );
    },
  );
}
