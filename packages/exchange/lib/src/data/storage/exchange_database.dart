import 'package:drift/drift.dart';

import 'exchange_database.drift.dart';

class ExchangeApiCredentials extends Table {
  TextColumn get environment => text().customConstraint(
    "NOT NULL CHECK (environment IN ('mainnet', 'testnet'))",
  )();
  TextColumn get encodedRecord => text().nullable()();

  @override
  Set<Column> get primaryKey => {environment};
}

class ExchangeBasicAuth extends Table {
  IntColumn get settingsId => integer()();
  TextColumn get username => text().nullable()();
  TextColumn get password => text().nullable()();

  @override
  Set<Column> get primaryKey => {settingsId};
}

class LegacyImportReceipts extends Table {
  TextColumn get id => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [ExchangeApiCredentials, ExchangeBasicAuth, LegacyImportReceipts],
)
class ExchangeDatabase extends $ExchangeDatabase {
  static const schema = 1;

  ExchangeDatabase(super.executor);

  @override
  int get schemaVersion => schema;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => transaction(() async {
      for (final table in allTables) {
        if (!await _hasTable(table.actualTableName)) {
          await migrator.createTable(table);
        }
      }
    }),
    onUpgrade: (_, _, _) async {
      // The owner schema starts at 1 and no earlier version was ever
      // published. drift also routes a downgrade here, so refusing every
      // upgrade keeps an existing file from being relabelled with a version
      // it does not satisfy.
      throw const _UnsupportedExchangeSchema();
    },
  );

  Future<bool> _hasTable(String name) async =>
      await customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: [Variable(name)],
      ).getSingleOrNull() !=
      null;
}

final class _UnsupportedExchangeSchema implements Exception {
  const _UnsupportedExchangeSchema();
}
