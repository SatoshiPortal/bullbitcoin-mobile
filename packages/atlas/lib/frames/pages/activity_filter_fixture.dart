import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter/foundation.dart';

/// The fixed variants of the Activity lists that are filtered ones.
///
/// A selection of the filter sheet is one variant, so the sheet reopens on the
/// selection that was made. The common selections have a name; any other
/// selection is its kinds in the sheet's order after [activityFilterPrefix].
const activityFilterPrefix = 'filter:';

const _named = <String, Set<TransactionHistoryFilterKind>>{
  'send': {TransactionHistoryFilterKind.send},
  'receive': {TransactionHistoryFilterKind.receive},
  'send-receive': {
    TransactionHistoryFilterKind.send,
    TransactionHistoryFilterKind.receive,
  },
  'sell': {TransactionHistoryFilterKind.sell},
  'buy': {TransactionHistoryFilterKind.buy},
  'sell-buy': {
    TransactionHistoryFilterKind.sell,
    TransactionHistoryFilterKind.buy,
  },
  'no-match': {TransactionHistoryFilterKind.transfer},
};

/// The variant a selection of the filter sheet stands for, without losing any
/// of its kinds. Choosing All, or nothing, is the unfiltered list.
String activityFilterVariant(Set<TransactionHistoryFilterKind> selected) {
  if (selected.contains(TransactionHistoryFilterKind.all) || selected.isEmpty) {
    return 'ready';
  }
  for (final named in _named.entries) {
    if (setEquals(named.value, selected)) return named.key;
  }
  return '$activityFilterPrefix${[for (final kind in TransactionHistoryFilterKind.values)
    if (selected.contains(kind)) kind.name].join('+')}';
}

/// The selection a filtered variant stands for, or null when [variant] is not
/// a filtered one.
Set<TransactionHistoryFilterKind>? activityFilterSelection(String variant) {
  if (variant == 'ready') return const {};
  final named = _named[variant];
  if (named != null) return named;
  if (!variant.startsWith(activityFilterPrefix)) return null;
  final kinds = <TransactionHistoryFilterKind>{};
  for (final name
      in variant.substring(activityFilterPrefix.length).split('+')) {
    final kind = TransactionHistoryFilterKind.values
        .where(
          (kind) =>
              kind.name == name && kind != TransactionHistoryFilterKind.all,
        )
        .firstOrNull;
    if (kind == null) return null;
    kinds.add(kind);
  }
  return kinds.isEmpty || activityFilterVariant(kinds) != variant
      ? null
      : kinds;
}
