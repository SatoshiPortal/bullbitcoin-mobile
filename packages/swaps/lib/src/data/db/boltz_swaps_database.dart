import 'package:drift/drift.dart';

import 'auto_swap_table.dart';

part 'boltz_swaps_database.g.dart';

/// Stored by name; the values are wire format carried over unchanged from the
/// app database's swaps table ('send', 'receive', 'onchain').
enum SwapRowDirection { send, receive, onchain }

/// Column-for-column the app database's `swaps` table at its final state
/// (app schema v14) — the migration copies rows across verbatim.
@DataClassName('SwapRow')
class Swaps extends Table {
  TextColumn get id => text().withLength(min: 12, max: 12)();
  TextColumn get type => text()();
  TextColumn get direction => textEnum<SwapRowDirection>()();
  TextColumn get status => text()();

  /// Chain-qualified persistence identity (`NetworkPersistenceCode`), never
  /// the environment alone: the same swap id can exist on Bitcoin and Liquid.
  TextColumn get network => text()();
  IntColumn get keyIndex => integer()();
  IntColumn get creationTime => integer()();
  IntColumn get completionTime => integer().nullable()();
  TextColumn get receiveWalletId => text().nullable()();
  TextColumn get sendWalletId => text().nullable()();
  TextColumn get invoice => text().nullable()();
  TextColumn get paymentAddress => text().nullable()();
  IntColumn get paymentAmount => integer().nullable()();
  TextColumn get receiveAddress => text().nullable()();
  TextColumn get receiveTxid => text().nullable()();
  TextColumn get sendTxid => text().nullable()();
  TextColumn get preimage => text().nullable()();
  TextColumn get refundAddress => text().nullable()();
  TextColumn get refundTxid => text().nullable()();
  IntColumn get boltzFees => integer().nullable()();
  IntColumn get lockupFees => integer().nullable()();
  IntColumn get claimFees => integer().nullable()();
  IntColumn get refundFees => integer().nullable()();
  IntColumn get serverNetworkFees => integer().nullable()();
  IntColumn get expectedOnchainAmount => integer().nullable()();
  BoolColumn get wasDirectPayment =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get recovered => boolean().withDefault(const Constant(false))();
  TextColumn get pendingLockupTx => text().nullable()();
  TextColumn get pendingLockupTxid => text().nullable()();
  TextColumn get provider => text().withDefault(const Constant('boltz'))();

  @override
  Set<Column> get primaryKey => {network, id};
}

/// One row per completed one-shot data migration (e.g. the legacy import
/// from the app database), so completion is committed atomically with the
/// imported rows instead of living in a separate preferences flag.
class SwapDataMigrations extends Table {
  TextColumn get name => text()();
  IntColumn get completedAt => integer()();

  @override
  Set<Column> get primaryKey => {name};
}

class LegacyImportReceipts extends Table {
  TextColumn get id => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The engine's own database. The app injects the [QueryExecutor] (file
/// location, WAL/busy-timeout pragmas, cross-isolate sharing are the app's
/// platform concerns); schema and row persistence remain owned by the engine.
@DriftDatabase(
  tables: [Swaps, SwapDataMigrations, AutoSwap, LegacyImportReceipts],
)
class BoltzSwapsDatabase extends _$BoltzSwapsDatabase {
  static const String name = 'boltz_swaps';
  static const schema = 1;

  BoltzSwapsDatabase(super.executor);

  @override
  int get schemaVersion => schema;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => transaction(() async {
      for (final table in allTables) {
        if (!await _hasTable(table.actualTableName)) await m.createTable(table);
      }
    }),
    onUpgrade: (_, _, _) async {
      // The owner schema starts at 1 and no earlier version was ever
      // published. drift also routes a downgrade here, so refusing every
      // upgrade keeps an existing file from being relabelled with a version
      // it does not satisfy.
      throw const _UnsupportedBoltzSchema();
    },
  );

  Future<bool> _hasTable(String name) async =>
      await customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: [Variable(name)],
      ).getSingleOrNull() !=
      null;

  Future<bool> dataMigrationDone(String migrationName) async =>
      await (select(
        swapDataMigrations,
      )..where((row) => row.name.equals(migrationName))).getSingleOrNull() !=
      null;

  /// Runs [import] and records [migrationName] as done in ONE transaction:
  /// either every imported row and the marker commit together, or nothing
  /// does. Skips silently when the marker already exists.
  Future<void> runDataMigration(
    String migrationName,
    Future<void> Function() import,
  ) async {
    if (await dataMigrationDone(migrationName)) return;
    await transaction(() async {
      // Re-check inside the transaction, and insert the marker with
      // insertOrIgnore: two isolates racing the first launch both import
      // (idempotent when the import itself is insert-if-absent) and both
      // commit cleanly instead of one failing on the marker's primary key.
      if (await dataMigrationDone(migrationName)) return;
      await import();
      await into(swapDataMigrations).insert(
        SwapDataMigrationsCompanion.insert(
          name: migrationName,
          completedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    });
  }
}

final class _UnsupportedBoltzSchema implements Exception {
  const _UnsupportedBoltzSchema();
}
