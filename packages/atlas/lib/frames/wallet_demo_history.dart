import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show bullTimeAgo;
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryNetwork,
        TransactionHistoryRowData,
        TransactionHistoryState,
        TransactionHistoryStatusData;
import 'package:material_ui/material_ui.dart';

typedef DemoTransaction = ({
  String id,
  String txId,
  String walletId,
  int sats,
  DateTime? confirmedAt,
  String address,
});

List<DemoTransaction> demoTransactions(DateTime clock) {
  var index = 0;
  DemoTransaction tx(
    String id,
    String walletId,
    int sats,
    Duration? age,
    String address,
  ) => (
    id: id,
    txId: (++index).toRadixString(16).padLeft(64, 'a'),
    walletId: walletId,
    sats: sats,
    confirmedAt: age == null ? null : clock.subtract(age),
    address: address,
  );
  const external = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdz';
  return [
    tx('sample-pending', demoBitcoinWalletId, -24000, null, external),
    tx(
      'sample-receive',
      demoBitcoinWalletId,
      125000,
      const Duration(hours: 2),
      demoBitcoinSavingsAddress,
    ),
    tx(
      'sample-send',
      demoBitcoinWalletId,
      -56000,
      const Duration(hours: 4),
      external,
    ),
    for (final (walletId, coins) in demoCoins.entries.map(
      (entry) => (entry.key, entry.value),
    ))
      if (walletId != demoSavingsWalletId)
        for (final (i, coin) in coins.indexed)
          if (coin.isReceive)
            tx(
              coin.id,
              walletId,
              coin.sats,
              coin.depth == 0 ? null : Duration(hours: 6, minutes: i),
              coin.address,
            ),
    tx(
      'sample-earlier-spend',
      demoBitcoinWalletId,
      -45000,
      const Duration(days: 1),
      external,
    ),
  ];
}

Map<int, List<DemoTransaction>> groupDemoTransactions(
  Iterable<DemoTransaction> transactions,
  DateTime clock,
) {
  final sorted = transactions.toList()
    ..sort(
      (a, b) => (b.confirmedAt ?? clock).compareTo(a.confirmedAt ?? clock),
    );
  return <int, List<DemoTransaction>>{
    for (final day in sorted.map((tx) => _day(tx, clock)).toSet())
      day: sorted.where((tx) => _day(tx, clock) == day).toList(),
  };
}

int _day(DemoTransaction tx, DateTime clock) {
  final date = tx.confirmedAt;
  return (date == null
          ? DateTime(clock.year, clock.month, clock.day, 24)
          : DateTime(date.year, date.month, date.day))
      .millisecondsSinceEpoch;
}

TransactionHistoryRowData demoTransactionRow(
  BuildContext context,
  DemoTransaction tx,
  DateTime clock,
) {
  final liquid = tx.walletId == demoLiquidWalletId;
  final date = tx.confirmedAt;
  return TransactionHistoryRowData(
    key: ValueKey(tx.id),
    direction: tx.sats < 0 ? .outgoing : .incoming,
    networkLabel:
        (liquid
                ? TransactionHistoryNetwork.liquid
                : TransactionHistoryNetwork.bitcoin)
            .label(context),
    signedSats: tx.sats,
    status: date == null
        ? TransactionHistoryStatusData(
            TransactionHistoryState.pending.label(context),
          )
        : TransactionHistoryStatusData(
            bullTimeAgo(context, date, clock: clock),
            stateLabel: TransactionHistoryState.confirmed.label(context),
          ),
    onTap: () => AtlasLink.open(
      context,
      'activity-transaction',
      pathParameters: {'txId': tx.id},
    ),
  );
}
