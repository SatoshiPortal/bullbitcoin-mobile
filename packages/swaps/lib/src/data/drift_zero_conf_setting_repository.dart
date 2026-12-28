import 'package:drift/drift.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart' show Err, NetworkEnv, Ok, Result;

import '../domain/entities/swap_failure.dart';
import '../domain/entities/zero_conf_policy.dart';
import '../log.dart';
import '../swap_diagnostic_category.dart';
import 'db/boltz_swaps_database.dart'
    show BoltzSwapsDatabase, ZeroConfSettingsCompanion;

/// The user's zero-conf choice in the swaps database, kept apart for each
/// environment.
final class DriftZeroConfSettingRepository {
  final BoltzSwapsDatabase _database;

  DriftZeroConfSettingRepository(this._database);

  /// The choice the engine acts on: a store that cannot be read accepts
  /// nothing unconfirmed, never the defaults.
  Future<ZeroConfPolicy> readOrNone(NetworkEnv environment) async =>
      switch (await read(environment)) {
        Ok(:final value) => value,
        Err() => ZeroConfPolicy.none,
      };

  @useResult
  Future<Result<ZeroConfPolicy, SwapsFailure>> read(
    NetworkEnv environment,
  ) async {
    try {
      final row =
          await (_database.select(_database.zeroConfSettings)
                ..where((table) => table.environment.equals(environment.name)))
              .getSingleOrNull();
      return Ok(
        row == null
            ? const ZeroConfPolicy()
            : ZeroConfPolicy(bitcoin: row.bitcoin, liquid: row.liquid),
      );
    } catch (e) {
      swapsLog.warning(
        'SWAPS: zero-conf setting not read op=read_zero_conf '
        'category=${swapDiagnosticCategory(e)}',
      );
      return const Err(SwapsStorageFailure());
    }
  }

  @useResult
  Future<Result<void, SwapsFailure>> write(
    NetworkEnv environment,
    ZeroConfPolicy policy,
  ) async {
    try {
      await _database
          .into(_database.zeroConfSettings)
          .insertOnConflictUpdate(
            ZeroConfSettingsCompanion.insert(
              environment: environment.name,
              bitcoin: Value(policy.bitcoin),
              liquid: Value(policy.liquid),
            ),
          );
      return const Ok(null);
    } catch (e) {
      swapsLog.warning(
        'SWAPS: zero-conf setting not stored op=write_zero_conf '
        'category=${swapDiagnosticCategory(e)}',
      );
      return const Err(SwapsStorageFailure());
    }
  }
}
