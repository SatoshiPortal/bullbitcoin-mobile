import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

/// The activity filter options, named by what they filter rather than by their
/// translated label: the sheet owns the wording in every locale.
enum TransactionHistoryFilterKind {
  all,
  send,
  receive,
  transfer,
  payjoin,
  sell,
  buy,
  withdraw,
  pay,
  funding,
  reward,
  refund;

  String label(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      all => loc.transactionFilterAll,
      send => loc.transactionFilterSend,
      receive => loc.transactionFilterReceive,
      transfer => loc.transactionFilterTransfer,
      payjoin => loc.transactionFilterPayjoin,
      sell => loc.transactionFilterSell,
      buy => loc.transactionFilterBuy,
      withdraw => loc.transactionFilterWithdraw,
      pay => loc.transactionFilterPay,
      funding => loc.transactionFilterFunding,
      reward => loc.transactionFilterReward,
      refund => loc.transactionFilterRefund,
    };
  }
}

/// Multi-select activity filters that apply immediately on tap.
///
/// An empty selection (or one containing [all]) represents "All" active.
abstract final class TransactionHistoryFilterSheet {
  static Future<void> show<T extends Object>({
    required BuildContext context,
    required Set<T> selected,
    required T all,
    required Map<T, TransactionHistoryFilterKind> walletTypes,
    required Map<T, TransactionHistoryFilterKind> orderTypes,
    required ValueChanged<Set<T>> onChanged,
  }) {
    final loc = TransactionsLocalizations.of(context);
    final available = {...walletTypes.keys, ...orderTypes.keys}..remove(all);
    return BullFilterSheet.show<Set<T>>(
      context: context,
      selection: selected.contains(all)
          ? <T>{}
          : selected.where(available.contains).toSet(),
      isActive: (selection) => selection.isNotEmpty,
      clear: (_) => <T>{},
      onChanged: (selection) => onChanged(Set<T>.unmodifiable(selection)),
      groups: (selection, select) => [
        for (final (title, types) in [
          (loc.activityWallet, walletTypes),
          (loc.activityOrders, orderTypes),
        ])
          if (types.isNotEmpty)
            BullFilterGroup<T>.multi(
              title: title,
              showAll: types.containsKey(all),
              selected: selection,
              options: {
                for (final MapEntry(:key, :value) in types.entries)
                  if (key != all) key: value.label(context),
              },
              onChanged: select,
            ),
      ],
    );
  }
}
