import 'package:atlas/frames/pages/activity_filter_fixture.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:material_ui/material_ui.dart';

/// One wallet transaction as the app's Activity row describes it.
TransactionHistoryEntryRow activityWalletRow(
  BuildContext context,
  DemoTransaction tx, {
  required bool showDivider,
}) {
  final outgoing = tx.sats < 0;
  final settledAt = tx.confirmedAt;
  return TransactionHistoryEntryRow(
    rowKey: ValueKey(tx.id),
    direction: outgoing ? .outgoing : .incoming,
    title: .kind(outgoing ? .sent : .received),
    network: tx.walletId == demoLiquidWalletId ? .liquid : .bitcoin,
    signedSats: tx.sats,
    currencyAmount: null,
    labels: const [],
    status: settledAt == null
        ? const .state(.pending)
        : .settled(.confirmed, settledAt),
    time: settledAt,
    walletScoped: false,
    amountDirection: null,
    highlightPendingIncoming: false,
    showFailedAmountSign: false,
    showDivider: showDivider,
    onTap: () => AtlasLink.follow(
      context,
      AtlasNavigationAction.openTransactionDetails,
      pathParameters: {'txId': tx.id},
    ),
  );
}

/// The exchange order rows of Activity.
TransactionHistoryEntryRow activityOrderRow(
  BuildContext context, {
  required String orderId,
  required bool buy,
  required int sats,
  required DateTime settledAt,
  required bool showDivider,
}) => TransactionHistoryEntryRow(
  rowKey: ValueKey(orderId),
  direction: .exchange,
  title: .kind(buy ? .boughtBitcoin : .soldBitcoin),
  network: .exchange,
  signedSats: sats,
  currencyAmount: null,
  labels: const [],
  status: .settled(.completed, settledAt),
  time: settledAt,
  walletScoped: false,
  amountDirection: buy ? .incoming : .outgoing,
  highlightPendingIncoming: false,
  showFailedAmountSign: false,
  showDivider: showDivider,
  onTap: () => AtlasLink.follow(
    context,
    AtlasNavigationAction.openOrderDetails,
    pathParameters: {'orderId': orderId},
  ),
);

/// The filter sheet reports its selection by choosing the variant of the list
/// that stands for it, so the reviewer sees the filtered list and the sheet
/// reopens on the same selection.
void activityFilterChosen(
  BuildContext context,
  String entryId,
  Set<TransactionHistoryFilterKind> selected,
) => AtlasFixtureVariants.select(
  context,
  entryId,
  activityFilterVariant(selected),
);
