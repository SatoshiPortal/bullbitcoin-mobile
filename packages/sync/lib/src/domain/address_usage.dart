import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'sync_failure.dart';
import 'wallet_snapshot.dart';
import 'wallet_values.dart';

/// Counts each transaction once per paying address and sums all supplied coins.
/// Liquid uses confidential addresses. Raw outputs include frozen coins.
@internal
@useResult
Result<Map<String, AddressUsage>, SyncFailure> computeAddressUsage({
  required ChainTransactionList transactions,
  required Iterable<NativeUtxo> utxos,
}) {
  final counts = <String, int>{};
  final balances = <String, BigInt>{};
  for (final transaction in transactions) {
    if (transaction.feeSat == null) {
      return const Err(SyncNeedsRepairFailure());
    }
    final destinations = switch (transaction) {
      BitcoinTransaction(:final outputs) => {
        for (final output in outputs) ?output.address,
      },
      LiquidTransaction(:final outputs) => {
        for (final output in outputs) output.confidentialAddress,
      },
    };
    for (final address in destinations) {
      counts.update(address, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  for (final coin in utxos) {
    final address = switch (coin) {
      BitcoinUtxo(:final address) => address,
      LiquidUtxo(:final confidentialAddress) => confidentialAddress,
    };
    if (address != null) {
      balances.update(
        address,
        (amount) => amount + coin.amountSat,
        ifAbsent: () => coin.amountSat,
      );
    }
  }
  return Ok(
    Map.unmodifiable({
      for (final address in {...counts.keys, ...balances.keys})
        address: (
          balanceSat: balances[address] ?? BigInt.zero,
          transactionCount: counts[address] ?? 0,
        ),
    }),
  );
}
