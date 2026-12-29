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

class ExchangeCacheOwner extends Table {
  TextColumn get environment => text()();
  IntColumn get ownerGeneration => integer().withDefault(const Constant(0))();
  TextColumn get accountFingerprint => text().nullable()();

  @override
  Set<Column> get primaryKey => {environment};
}

class ExchangeOrderCache extends Table {
  TextColumn get environment => text()();
  TextColumn get orderId => text()();
  IntColumn get createdAtMs => integer()();
  TextColumn get orderType => text()();
  IntColumn get isTerminal => integer()();
  IntColumn get fromListSync => integer()();
  IntColumn get payloadVersion => integer()();
  TextColumn get bitcoinTxId => text().nullable()();
  TextColumn get liquidTxId => text().nullable()();
  TextColumn get payjoinTxId => text().nullable()();
  TextColumn get payloadJson => text()();
  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {environment, orderId};
}

class ExchangeLimitOrderCache extends Table {
  TextColumn get environment => text()();
  TextColumn get limitOrderId => text()();
  IntColumn get createdAtMs => integer()();
  IntColumn get isOpen => integer()();
  IntColumn get payloadVersion => integer()();
  TextColumn get payloadJson => text()();
  IntColumn get updatedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {environment, limitOrderId};
}

class ExchangeOrderSyncState extends Table {
  TextColumn get environment => text()();
  IntColumn get backfillComplete => integer()();
  IntColumn get reconcileRequired => integer().withDefault(const Constant(0))();
  IntColumn get hadRejectedRows => integer()();
  IntColumn get payloadVersion => integer()();
  IntColumn get lastSyncedAtMs => integer().nullable()();
  IntColumn get lastFullReconcileAtMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {environment};
}

class ExchangeOrderGuards extends Table {
  TextColumn get environment => text()();
  TextColumn get scope => text().customConstraint(
    "NOT NULL CHECK (scope IN ('orders', 'limit_orders'))",
  )();
  TextColumn get itemId => text()();
  TextColumn get guardKind => text().customConstraint(
    "NOT NULL CHECK (guard_kind IN ('terminal', 'pending_create'))",
  )();
  TextColumn get statusValue => text()();
  IntColumn get referenceDeadlineMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {environment, scope, itemId};
}

@DriftDatabase(
  tables: [
    ExchangeApiCredentials,
    ExchangeBasicAuth,
    LegacyImportReceipts,
    ExchangeCacheOwner,
    ExchangeOrderCache,
    ExchangeLimitOrderCache,
    ExchangeOrderSyncState,
    ExchangeOrderGuards,
  ],
)
class ExchangeDatabase extends $ExchangeDatabase {
  static const schema = 1;

  static const cacheTableNames = <String>[
    'exchange_cache_owner',
    'exchange_order_cache',
    'exchange_limit_order_cache',
    'exchange_order_sync_state',
    'exchange_order_guards',
  ];

  static const _cacheIndexes = <String>[
    'CREATE INDEX IF NOT EXISTS idx_exchange_order_cache_env_created '
        'ON exchange_order_cache (environment, created_at_ms DESC, order_id DESC)',
    'CREATE INDEX IF NOT EXISTS idx_exchange_order_cache_env_open '
        'ON exchange_order_cache (environment, is_terminal)',
    'CREATE INDEX IF NOT EXISTS idx_exchange_order_cache_env_btc_tx '
        'ON exchange_order_cache (environment, bitcoin_tx_id)',
    'CREATE INDEX IF NOT EXISTS idx_exchange_order_cache_env_liq_tx '
        'ON exchange_order_cache (environment, liquid_tx_id)',
    'CREATE INDEX IF NOT EXISTS idx_exchange_order_cache_env_pj_tx '
        'ON exchange_order_cache (environment, payjoin_tx_id)',
    'CREATE INDEX IF NOT EXISTS idx_exchange_limit_order_cache_env_created '
        'ON exchange_limit_order_cache (environment, created_at_ms DESC, limit_order_id DESC)',
    'CREATE INDEX IF NOT EXISTS idx_exchange_limit_order_cache_env_open '
        'ON exchange_limit_order_cache (environment, is_open)',
  ];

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
      for (final indexSql in _cacheIndexes) {
        await customStatement(indexSql);
      }
      await customStatement(
        "INSERT OR IGNORE INTO exchange_cache_owner (environment, owner_generation, account_fingerprint) "
        "VALUES ('mainnet', 0, NULL), ('testnet', 0, NULL)",
      );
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
