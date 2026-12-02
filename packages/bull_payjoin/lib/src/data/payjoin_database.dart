import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart';

import 'payjoin_database.steps.dart';

part 'payjoin_database.g.dart';

@DataClassName('PayjoinSenderRow')
class PayjoinSenders extends Table {
  // The persisted chain-qualified network code (a BitcoinNetwork
  // persistenceCode). It is part of the identity: one sender URI may exist
  // once per network in the same database.
  TextColumn get network => text()();
  TextColumn get uri => text()();
  TextColumn get sender => text()();
  TextColumn get walletId => text()();
  TextColumn get originalPsbt => text()();
  TextColumn get originalTxId => text()();
  IntColumn get amountSat => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get expireAfterSec => integer()();
  TextColumn get proposalPsbt => text().nullable()();
  TextColumn get txId => text().nullable()();
  BoolColumn get isExpired => boolean()();
  BoolColumn get isCompleted => boolean()();
  BoolColumn get isAborted => boolean()();
  // A payment of this session may be on the network without a recorded
  // outcome: one of its transactions went to broadcast or was observed, or
  // the sender's original was delivered to the receiver, who can broadcast
  // it at any time (BIP 77). Such a session is never expired from a later
  // negative lookup. Senders that were unfinished when this column arrived
  // are assumed to hold it.
  BoolColumn get hasNetworkEvidence =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {network, uri};
}

@DataClassName('PayjoinReceiverRow')
class PayjoinReceivers extends Table {
  // See PayjoinSenders.network: part of the identity, so one receiver id may
  // exist once per network.
  TextColumn get network => text()();
  TextColumn get id => text()();
  TextColumn get address => text()();
  TextColumn get receiver => text()();
  TextColumn get walletId => text()();
  TextColumn get pjUri => text()();
  Int64Column get maxFeeRateSatPerVb => int64()();
  IntColumn get createdAt => integer()();
  IntColumn get expireAfterSec => integer()();
  BlobColumn get originalTxBytes => blob().nullable()();
  TextColumn get originalTxId => text().nullable()();
  IntColumn get amountSat => integer().nullable()();
  TextColumn get proposalPsbt => text().nullable()();
  TextColumn get txId => text().nullable()();
  BoolColumn get isExpired => boolean()();
  BoolColumn get isCompleted => boolean()();
  BoolColumn get isAborted => boolean()();
  // A buy order payout from the Bull Bitcoin exchange, gated by the buy
  // switch instead of the receive switch. Rows created before this column
  // arrived were all created by the receive flow, hence the default.
  BoolColumn get isTrade => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {network, id};
}

@DataClassName('PayjoinPolicyRow')
class PayjoinPolicies extends Table {
  IntColumn get id => integer()();
  // The original single switch; it now governs receiving from users only.
  BoolColumn get receiveEnabled => boolean().named('enabled')();
  BoolColumn get sendEnabled => boolean().withDefault(const Constant(false))();
  BoolColumn get buyEnabled => boolean().withDefault(const Constant(true))();
  BoolColumn get sellEnabled => boolean().withDefault(const Constant(true))();
  IntColumn get minimumAmountSat => integer()();
  IntColumn get sessionLifetimeSeconds => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('PayjoinMigrationRow')
class PayjoinMigrations extends Table {
  TextColumn get name => text()();
  DateTimeColumn get completedAt => dateTime()();
  IntColumn get sourceSchemaVersion => integer()();
  IntColumn get senderCount => integer()();
  IntColumn get receiverCount => integer()();
  TextColumn get verificationDigest => text()();

  @override
  Set<Column<Object>> get primaryKey => {name};
}

class LegacyImportReceipts extends Table {
  TextColumn get id => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    PayjoinSenders,
    PayjoinReceivers,
    PayjoinPolicies,
    PayjoinMigrations,
    LegacyImportReceipts,
  ],
)
final class PayjoinDatabase extends _$PayjoinDatabase {
  static const schema = 3;

  PayjoinDatabase._(super.executor);

  factory PayjoinDatabase.fromExecutor(QueryExecutor executor) =
      PayjoinDatabase._;

  factory PayjoinDatabase.forTesting(QueryExecutor executor) =
      PayjoinDatabase._;

  @override
  int get schemaVersion => schema;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => transaction(() async {
      if (!await _hasReceiptsTable()) await m.createAll();
    }),
    onUpgrade: (m, from, to) async {
      if (from < 1 || from >= to || to > schema) {
        throw const _UnsupportedPayjoinSchema();
      }
      await _upgrade(m, from, to);
    },
  );

  Future<bool> _hasReceiptsTable() async =>
      await customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'legacy_import_receipts'",
      ).getSingleOrNull() !=
      null;

  OnUpgrade get _upgrade => stepByStep(
    from1To2: (m, schema) async {
      await m.addColumn(
        schema.payjoinReceivers,
        schema.payjoinReceivers.isTrade,
      );
      await m.addColumn(
        schema.payjoinPolicies,
        schema.payjoinPolicies.sendEnabled,
      );
      await m.addColumn(
        schema.payjoinPolicies,
        schema.payjoinPolicies.buyEnabled,
      );
      await m.addColumn(
        schema.payjoinPolicies,
        schema.payjoinPolicies.sellEnabled,
      );
      // The single switch used to gate sending as well: a user who turned
      // it on keeps payjoin on both sides of a payment with another user.
      await customStatement(
        'UPDATE payjoin_policies SET send_enabled = enabled',
      );
    },
    from2To3: (m, schema) async {
      await transaction(() => _upgradeToNetworkIdentity(m));
    },
  );

  /// Rebuilds both session tables for the network-qualified identity.
  ///
  /// The step is idempotent and validates its starting point instead of
  /// trusting the schema version alone. A database already shaped exactly like
  /// the final schema is left untouched (a crash after the copies commit but
  /// before `user_version` is written, or a second connection racing this
  /// one); a database shaped exactly like the published v2 schema is
  /// transformed; any mixed, partial or extended shape throws before a single
  /// statement runs, so readiness is never recorded over it. The whole table
  /// shape is checked, not just the identity columns: a table missing a
  /// business column cannot be read or written by this schema, and a rebuild
  /// would fail on it half-way instead of refusing it up front.
  Future<void> _upgradeToNetworkIdentity(Migrator m) async {
    final senders = await _inspect('payjoin_senders');
    final receivers = await _inspect('payjoin_receivers');
    final sendersFinal = senders.matchesFinal(
      _declaredShape(payjoinSenders),
      idColumn: 'uri',
    );
    final receiversFinal = receivers.matchesFinal(
      _declaredShape(payjoinReceivers),
      idColumn: 'id',
    );
    final sendersLegacy = senders.matchesLegacy(
      _publishedV2Senders,
      idColumn: 'uri',
    );
    final receiversLegacy = receivers.matchesLegacy(
      _publishedV2Receivers,
      idColumn: 'id',
    );

    if (sendersFinal && receiversFinal) {
      _requireNetworkCodes(await _distinctNetworks('payjoin_senders'));
      _requireNetworkCodes(await _distinctNetworks('payjoin_receivers'));
      await _ensureReceiptsTable(m);
      return;
    }
    if (!(sendersLegacy && receiversLegacy)) {
      throw const _UnsupportedPayjoinSchema();
    }
    _requireLegacyFlags(await _distinctTestFlags('payjoin_senders'));
    _requireLegacyFlags(await _distinctTestFlags('payjoin_receivers'));

    await _rebuildSenders(m);
    await _rebuildReceivers(m);
    await _ensureReceiptsTable(m);
  }

  Future<void> _ensureReceiptsTable(Migrator m) async {
    if (!await _hasReceiptsTable()) {
      await m.createTable(legacyImportReceipts);
    }
  }

  Future<_TableShape> _inspect(String table) async {
    final indexes = await customSelect("PRAGMA index_list('$table')").get();
    final indexColumns = <String, List<String>>{};
    for (final index in indexes) {
      final name = index.read<String>('name');
      if (index.read<String>('origin') != 'pk') continue;
      final info = await customSelect("PRAGMA index_info('$name')").get();
      final ordered = <(int, String)>[
        for (final row in info)
          (row.read<int>('seqno'), row.read<String>('name')),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      indexColumns[name] = [for (final (_, column) in ordered) column];
    }
    return _TableShape.from(
      columns: await customSelect("PRAGMA table_info('$table')").get(),
      primaryKeyIndex: indexColumns.isEmpty ? null : indexColumns.values.first,
    );
  }

  Future<void> _rebuildSenders(Migrator m) async {
    await customStatement(
      'ALTER TABLE payjoin_senders RENAME TO payjoin_senders_legacy',
    );
    await m.createTable(payjoinSenders);
    await customStatement('''
      INSERT INTO payjoin_senders (
        network, uri, sender, wallet_id, original_psbt, original_tx_id,
        amount_sat, created_at, expire_after_sec, proposal_psbt, tx_id,
        is_expired, is_completed, is_aborted, has_network_evidence
      )
      SELECT
        CASE is_testnet WHEN 0 THEN 'bitcoinMainnet'
                        WHEN 1 THEN 'bitcoinTestnet' END,
        uri, sender, wallet_id, original_psbt, original_tx_id,
        amount_sat, created_at, expire_after_sec, proposal_psbt, tx_id,
        is_expired, is_completed, is_aborted, 0
      FROM payjoin_senders_legacy
    ''');
    // Schema 2 kept no trace of a payment that went out without a recorded
    // outcome. An unfinished sender is therefore assumed to hold evidence;
    // only sessions created after the upgrade start without. This remains
    // idempotent: the rebuilt table always starts every row at 0.
    await customStatement(
      'UPDATE payjoin_senders SET has_network_evidence = 1 '
      'WHERE is_expired = 0 AND is_completed = 0 AND is_aborted = 0',
    );
    await customStatement('DROP TABLE payjoin_senders_legacy');
  }

  Future<void> _rebuildReceivers(Migrator m) async {
    await customStatement(
      'ALTER TABLE payjoin_receivers RENAME TO payjoin_receivers_legacy',
    );
    await m.createTable(payjoinReceivers);
    await customStatement('''
      INSERT INTO payjoin_receivers (
        network, id, address, receiver, wallet_id, pj_uri,
        max_fee_rate_sat_per_vb, created_at, expire_after_sec,
        original_tx_bytes, original_tx_id, amount_sat, proposal_psbt, tx_id,
        is_expired, is_completed, is_aborted, is_trade
      )
      SELECT
        CASE is_testnet WHEN 0 THEN 'bitcoinMainnet'
                        WHEN 1 THEN 'bitcoinTestnet' END,
        id, address, receiver, wallet_id, pj_uri,
        max_fee_rate_sat_per_vb, created_at, expire_after_sec,
        original_tx_bytes, original_tx_id, amount_sat, proposal_psbt, tx_id,
        is_expired, is_completed, is_aborted, is_trade
      FROM payjoin_receivers_legacy
    ''');
    await customStatement('DROP TABLE payjoin_receivers_legacy');
  }

  Future<List<String>> _distinctNetworks(String table) async => [
    for (final row in await customSelect(
      'SELECT DISTINCT network FROM $table',
    ).get())
      row.read<String>('network'),
  ];

  Future<List<int>> _distinctTestFlags(String table) async => [
    for (final row in await customSelect(
      'SELECT DISTINCT is_testnet FROM $table',
    ).get())
      row.read<int>('is_testnet'),
  ];

  void _requireNetworkCodes(List<String> codes) {
    for (final code in codes) {
      if (tryNetworkFromPersistenceCode(code) is! BitcoinNetwork) {
        throw const _UnsupportedPayjoinSchema();
      }
    }
  }

  void _requireLegacyFlags(List<int> flags) {
    if (flags.any((flag) => flag != 0 && flag != 1)) {
      throw const _UnsupportedPayjoinSchema();
    }
  }
}

/// The published v2 `payjoin_senders`: every column, and whether it is
/// `NOT NULL`. A v1 file reaches this step through `from1To2` and has the same
/// session columns (v1 differs only in the policy switches and receiver
/// `is_trade`, which v2 added). The shape is declared rather than derived
/// because the session tables have since moved on; a v2 file that carries
/// another column, or misses one, is not one this step understands.
const _publishedV2Senders = {
  'uri': true,
  'is_testnet': true,
  'sender': true,
  'wallet_id': true,
  'original_psbt': true,
  'original_tx_id': true,
  'amount_sat': true,
  'created_at': true,
  'expire_after_sec': true,
  'proposal_psbt': false,
  'tx_id': false,
  'is_expired': true,
  'is_completed': true,
  'is_aborted': true,
};

/// The published v2 `payjoin_receivers`, with the same meaning as
/// [_publishedV2Senders].
const _publishedV2Receivers = {
  'id': true,
  'address': true,
  'is_testnet': true,
  'receiver': true,
  'wallet_id': true,
  'pj_uri': true,
  'max_fee_rate_sat_per_vb': true,
  'created_at': true,
  'expire_after_sec': true,
  'original_tx_bytes': false,
  'original_tx_id': false,
  'amount_sat': false,
  'proposal_psbt': false,
  'tx_id': false,
  'is_expired': true,
  'is_completed': true,
  'is_aborted': true,
  'is_trade': true,
};

/// The shape drift creates for [table]: every declared column, and whether it
/// is `NOT NULL`.
///
/// Read from the table definition rather than restated, so a schema edit
/// cannot leave this step accepting a table that no longer matches it. Should
/// a later schema add a column, this step must keep validating the v3 shape it
/// copies into: freeze the expectation at that point instead of letting it
/// follow the live table.
Map<String, bool> _declaredShape(TableInfo<Table, dynamic> table) => {
  for (final column in table.$columns) column.$name: !column.$nullable,
};

final class _TableShape {
  /// Column name -> whether it is `NOT NULL`.
  final Map<String, bool> columns;
  final List<String> primaryKey;
  final List<String>? primaryKeyIndex;

  const _TableShape._({
    required this.columns,
    required this.primaryKey,
    required this.primaryKeyIndex,
  });

  factory _TableShape.from({
    required List<QueryRow> columns,
    required List<String>? primaryKeyIndex,
  }) {
    final parsed = <String, bool>{};
    final keyed = <(int, String)>[];
    for (final column in columns) {
      final name = column.read<String>('name');
      parsed[name] = column.read<int>('notnull') == 1;
      final position = column.read<int>('pk');
      if (position > 0) keyed.add((position, name));
    }
    keyed.sort((a, b) => a.$1.compareTo(b.$1));
    return _TableShape._(
      columns: parsed,
      primaryKey: [for (final (_, name) in keyed) name],
      primaryKeyIndex: primaryKeyIndex,
    );
  }

  bool get _hasPkIndex => primaryKeyIndex != null;

  /// Exactly the final table: every column drift creates, with its
  /// nullability, and the network-qualified primary key.
  bool matchesFinal(Map<String, bool> expected, {required String idColumn}) =>
      _sameColumns(expected) &&
      primaryKey.length == 2 &&
      primaryKey[0] == 'network' &&
      primaryKey[1] == idColumn &&
      _hasPkIndex &&
      _sameList(primaryKeyIndex, primaryKey);

  /// Exactly the published v2 table, keyed by its single identity column.
  bool matchesLegacy(Map<String, bool> expected, {required String idColumn}) =>
      _sameColumns(expected) &&
      primaryKey.length == 1 &&
      primaryKey.single == idColumn &&
      _hasPkIndex &&
      _sameList(primaryKeyIndex, primaryKey);

  bool _sameColumns(Map<String, bool> expected) =>
      columns.length == expected.length &&
      expected.entries.every((entry) => columns[entry.key] == entry.value);

  static bool _sameList(List<String>? left, List<String> right) =>
      left != null &&
      left.length == right.length &&
      Iterable.generate(left.length).every((i) => left[i] == right[i]);
}

final class _UnsupportedPayjoinSchema implements Exception {
  const _UnsupportedPayjoinSchema();
}
