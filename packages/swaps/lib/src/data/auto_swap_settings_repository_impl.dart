import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart'
    show LiquidNetwork, NetworkPersistenceCode;

import '../domain/auto_swap_settings_repository.dart';
import '../domain/entities/auto_swap.dart';
import 'db/boltz_swaps_database.dart'
    show AutoSwapCompanion, BoltzSwapsDatabase;

/// Reads and writes autoswap settings under the Liquid network they apply to.
///
/// The published rows 1 and 2 (mainnet, testnet) are migrated to
/// `liquidMainnet` / `liquidTestnet` by the cutover; this repository never
/// reads another network's settings, including for Regtest.
class AutoSwapSettingsRepositoryImpl implements AutoSwapSettingsRepository {
  final BoltzSwapsDatabase _database;

  AutoSwapSettingsRepositoryImpl(this._database);

  @override
  Future<AutoSwap> getAutoSwapParams(LiquidNetwork network) async {
    final row =
        await (_database.select(_database.autoSwap)
              ..where((table) => table.network.equals(network.persistenceCode)))
            .getSingleOrNull();
    // A network with no row yet starts from the same thresholds as every
    // other network, disabled: Regtest must never inherit another network's
    // consent, recipient or blocking flags.
    return row == null
        ? const AutoSwap(enabled: false)
        : AutoSwap(
            enabled: row.enabled,
            balanceThresholdSats: row.balanceThresholdSats,
            triggerBalanceSats: row.triggerBalanceSats,
            feeThresholdPercent: row.feeThresholdPercent,
            blockTillNextExecution: row.blockTillNextExecution,
            alwaysBlock: row.alwaysBlock,
            recipientWalletId: row.recipientWalletId,
            showWarning: row.showWarning,
          );
  }

  @override
  Future<void> updateAutoSwapParams(
    LiquidNetwork network,
    AutoSwap params, {
    bool Function()? canCommit,
  }) async {
    final code = network.persistenceCode;
    try {
      await _database.transaction(() async {
        if (canCommit?.call() == false) return;
        final existing = await (_database.select(
          _database.autoSwap,
        )..where((table) => table.network.equals(code))).getSingleOrNull();
        if (canCommit?.call() == false) return;
        final companion = AutoSwapCompanion(
          id: existing == null ? const Value.absent() : Value(existing.id),
          network: Value(code),
          enabled: Value(params.enabled),
          balanceThresholdSats: Value(params.balanceThresholdSats),
          triggerBalanceSats: Value(params.triggerBalanceSats),
          feeThresholdPercent: Value(params.feeThresholdPercent),
          blockTillNextExecution: Value(params.blockTillNextExecution),
          alwaysBlock: Value(params.alwaysBlock),
          recipientWalletId: Value(params.recipientWalletId),
          showWarning: Value(params.showWarning),
        );
        if (existing == null) {
          await _database.into(_database.autoSwap).insert(companion);
        } else {
          await (_database.update(
            _database.autoSwap,
          )..where((table) => table.network.equals(code))).write(companion);
        }
        if (canCommit?.call() == false) throw const _AutoSwapWriteCancelled();
      });
    } on _AutoSwapWriteCancelled {
      // Throwing inside the transaction rolls back the already-issued write.
    }
  }
}

final class _AutoSwapWriteCancelled implements Exception {
  const _AutoSwapWriteCancelled();
}
