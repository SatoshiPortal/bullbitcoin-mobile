import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException, Database;

import 'labels_database.dart';
import 'labels_store.dart';

const labelsImportReceipt = 'split-v1/labels';
const labelsFreshReceipt = 'fresh-v1/labels';

final class LabelsImport implements LegacyImportParticipant {
  final File file;
  final DatabaseKeys? _testingKeys;
  final Future<void> Function(String)? _checkpoint;

  LabelsImport({required this.file}) : _testingKeys = null, _checkpoint = null;

  LabelsImport._testing(this.file, this._testingKeys, this._checkpoint);

  @override
  String get ownerId => 'labels';

  @override
  Future<bool> hasState() async => [
    '',
    '-wal',
    '-shm',
    '-journal',
    '.retire-pending',
  ].any((suffix) => File('${file.path}$suffix').existsSync());

  @override
  Future<Result<PreparedOwner, LegacyImportFailure>> prepare(
    ExclusiveAdmission admission,
    OwnerOrigin origin,
  ) async {
    final result = await LabelsStore.open(
      file,
      admission,
      existing: false,
      testingKeys: _testingKeys,
    );
    return switch (result) {
      Ok(:final value) => Ok(_PreparedLabels(value, _checkpoint)),
      Err(:final failure) => Err(_openFailure(failure)),
    };
  }

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> inspect(
    LifecycleAdmission admission,
  ) async {
    final opened = await LabelsStore.open(
      file,
      admission,
      existing: true,
      testingKeys: _testingKeys,
    );
    if (opened case Err(:final failure)) return Err(_openFailure(failure));
    final store = (opened as Ok<LabelsStore, DatabaseOpenFailure>).value;
    try {
      return await readLabelsReadiness(store.database);
    } finally {
      await store.handle.close();
    }
  }
}

// Internal harness only; deliberately absent from the migration entry library.
@visibleForTesting
LabelsImport createLabelsImportForTesting({
  required File file,
  required DatabaseKeys keys,
  Future<void> Function(String)? checkpoint,
}) => LabelsImport._testing(file, keys, checkpoint);

LegacyImportFailure _openFailure(DatabaseOpenFailure failure) =>
    failure is DatabaseNotReady ||
        failure is DatabaseKeyUnavailable &&
            failure.reason == DatabaseKeyProblem.locked
    ? const LegacyImportDeferred()
    : const LegacyImportUnavailable();

Future<Result<OwnerReadiness, LegacyImportFailure>> readLabelsReadiness(
  LabelsDatabase database,
) async {
  try {
    final rows = await database
        .customSelect('SELECT id FROM legacy_import_receipts')
        .get();
    if (rows.isEmpty) return const Ok(OwnerReadiness.pending);
    if (rows.length != 1) return const Err(LegacyImportVerificationFailed());
    return switch (rows.single.data['id']) {
      labelsImportReceipt => const Ok(OwnerReadiness.imported),
      labelsFreshReceipt => const Ok(OwnerReadiness.initialized),
      _ => const Err(LegacyImportVerificationFailed()),
    };
  } on DriftRemoteException {
    return const Err(LegacyImportUnavailable());
  } on SqliteException {
    return const Err(LegacyImportUnavailable());
  }
}

const _labelColumns = 'id,label,reference,type,origin';
const _freezeColumns = 'wallet_id,tx_id,vout';
const _tables = {'labels': _labelColumns};

/// The rows of one source table that are copied, split by the shared wallet
/// partition. Every source row has exactly one disposition, so the three
/// counts must add up to the source total.
final class _Selection {
  final List<List<Object?>> rows = [];
  int imported = 0;
  int excluded = 0;
  int quarantined = 0;

  /// Copied freezes attributed to a quarantined or missing wallet. They stay
  /// inside [imported] because they are preserved spending constraints, not
  /// admitted wallet history.
  int preservedConstraints = 0;

  bool accountsFor(Object? total) =>
      total is int &&
      total == imported + excluded + quarantined &&
      preservedConstraints <= imported;
}

final class _PreparedLabels implements PreparedOwner {
  final LabelsStore store;
  final Future<void> Function(String)? checkpoint;

  const _PreparedLabels(this.store, this.checkpoint);

  @override
  Future<Result<void, LegacyImportFailure>> importLegacy(
    LegacySource source,
  ) async {
    try {
      final result = await store.database.transaction(() async {
        final ready = await receipt();
        if (ready case Ok(value: OwnerReadiness.imported)) {
          return const Ok<void, LegacyImportFailure>(null);
        }
        if (ready case Err(:final failure)) {
          return Err<void, LegacyImportFailure>(failure);
        }
        if (ready case Ok(value: OwnerReadiness.initialized)) {
          return const Err<void, LegacyImportFailure>(
            LegacyImportVerificationFailed(),
          );
        }
        await _requireEmpty();
        return importLegacyDatabase(
          id: labelsImportReceipt,
          source: source.file,
          sourceSchemaVersion: source.schemaVersion,
          destination: store.database,
          copyAndVerify: (source) async {
            final LegacyWalletPartition partition;
            try {
              // One classification from `wallet_metadatas` serves both tables;
              // unreadable evidence fails closed instead of inferring.
              partition = readLegacyWalletPartition(source);
            } on FormatException {
              return false;
            }
            final sourceVersion = _sourceDataVersion(source);
            final sequence = readLegacyLabelsSequence(source);

            final labels = _selectLabels(source, partition);
            if (!labels.accountsFor(_sourceCount(source, 'labels'))) {
              return false;
            }
            await _insertRows('labels', _labelColumns, labels.rows);
            await checkpoint?.call('import-rows');
            if (!await _exactlyCopied('labels', _labelColumns, labels.rows)) {
              return false;
            }

            final freezes = _selectFreezes(source, partition);
            if (!freezes.accountsFor(_sourceCount(source, 'frozen_utxos'))) {
              return false;
            }
            await _insertFreezes(freezes.rows);
            await checkpoint?.call('import-rows');
            if (!await _freezesCopied(freezes.rows)) return false;

            // A freeze can allocate ids the source never had, so the restored
            // high-water mark covers both what the source allocated and what
            // the destination holds: no id is ever handed out twice.
            final allocated = await _destinationMaximum();
            final restored = sequence == null
                ? (allocated == 0 ? null : allocated)
                : (sequence > allocated ? sequence : allocated);
            await store.database.customStatement(
              "DELETE FROM sqlite_sequence WHERE name = 'labels'",
            );
            if (restored case final value?) {
              await store.database.customStatement(
                "INSERT INTO sqlite_sequence (name,seq) VALUES ('labels',?)",
                [value],
              );
            }
            await checkpoint?.call('import-sequence');
            if (await readLabelsSequence(store.database) != restored) {
              return false;
            }
            // A read transaction over an unchanged source is the whole proof
            // that every row and byte was preserved.
            if (_sourceDataVersion(source) != sourceVersion) return false;
            await checkpoint?.call('import-verify');
            return true;
          },
        );
      });
      if (result is Ok<void, LegacyImportFailure>) {
        await checkpoint?.call('import-commit');
      }
      return result;
    } on _Conflict {
      return const Err(LegacyImportVerificationFailed());
    } on DriftRemoteException {
      return const Err(LegacyImportUnavailable());
    } on SqliteException {
      return const Err(LegacyImportUnavailable());
    }
  }

  Future<void> _requireEmpty() async {
    for (final table in _tables.keys) {
      if ((await store.database
              .customSelect('SELECT 1 FROM $table LIMIT 1')
              .get())
          .isNotEmpty) {
        throw const _Conflict();
      }
    }
    final sequence = await readLabelsSequence(store.database);
    if (sequence != null && sequence != 0) throw const _Conflict();
  }

  /// Configuration and global labels have no origin and are copied with the
  /// empty-string origin the destination uses for them.
  /// An admitted origin is copied verbatim; an excluded one is dropped. A
  /// quarantined origin, or one absent from the source partition, quarantines
  /// the label: a label carries no independent network proof, so it is never
  /// inferred into the destination.
  static _Selection _selectLabels(
    Database source,
    LegacyWalletPartition partition,
  ) {
    final selection = _Selection();
    for (final row in source.select(
      'SELECT $_labelColumns FROM labels ORDER BY $_labelColumns',
    )) {
      final origin = row['origin'];
      if (origin == null || origin == '' || _isAdmitted(partition, origin)) {
        // The destination stores an unattributed origin as '' (never NULL).
        selection.rows.add([
          for (final entry in row.entries)
            entry.key == 'origin' && origin == null ? '' : entry.value,
        ]);
        selection.imported++;
      } else if (_isExcluded(partition, origin)) {
        selection.excluded++;
      } else {
        selection.quarantined++;
      }
    }
    return selection;
  }

  /// A freeze attributed to an excluded wallet is dropped with its wallet. An
  /// admitted, quarantined or missing wallet keeps its freeze verbatim: omitting
  /// a restriction attributed to an unknown wallet could enable a spend, so it
  /// is preserved as an imported constraint, never as admitted wallet history.
  static _Selection _selectFreezes(
    Database source,
    LegacyWalletPartition partition,
  ) {
    final selection = _Selection();
    for (final row in source.select(
      'SELECT $_freezeColumns FROM frozen_utxos ORDER BY $_freezeColumns',
    )) {
      final wallet = row['wallet_id'];
      if (_isExcluded(partition, wallet)) {
        selection.excluded++;
        continue;
      }
      if (!_isAdmitted(partition, wallet)) selection.preservedConstraints++;
      selection.rows.add(row.values.toList());
      selection.imported++;
    }
    return selection;
  }

  static bool _isAdmitted(LegacyWalletPartition partition, Object? id) =>
      id is String &&
      partition.classes[id] == LegacyWalletClass.admittedMainnet;

  static bool _isExcluded(LegacyWalletPartition partition, Object? id) =>
      id is String && partition.excludedIds.contains(id);

  static int _sourceCount(Database source, String table) =>
      source.select('SELECT COUNT(*) AS total FROM $table').single['total']
          as int;

  static int _sourceDataVersion(Database source) =>
      source.select('PRAGMA data_version').single.values.single as int;
  Future<int> _destinationMaximum() async {
    final row = (await store.database.customSelect(_maximumSql).get()).single;
    return row.read<int>('maximum');
  }

  Future<void> _insertRows(
    String table,
    String columns,
    List<List<Object?>> rows,
  ) async {
    final placeholders = List.filled(columns.split(',').length, '?').join(',');
    for (final values in rows) {
      await store.database.customStatement(
        'INSERT INTO $table ($columns) VALUES ($placeholders)',
        values,
      );
    }
  }

  /// Legacy `frozen_utxos` rows become the BIP329 `spendable: false` flag in
  /// the same labels table. The flag goes on the first output record of the
  /// same attribution, which keeps its text; a textless record is added only
  /// when that attribution has no output record for the outpoint.
  Future<void> _insertFreezes(List<List<Object?>> rows) async {
    for (final row in rows) {
      final reference = '${row[1]}:${row[2]}';
      final flagged = await store.database.customUpdate(
        'UPDATE labels SET spendable = 0 WHERE id = ('
        'SELECT MIN(id) FROM labels '
        'WHERE reference = ? AND type = ? AND origin = ?)',
        variables: [Variable(reference), Variable('output'), Variable(row[0])],
      );
      if (flagged > 0) continue;
      await store.database.customStatement(
        'INSERT OR REPLACE INTO labels '
        '(label, reference, type, origin, spendable) '
        "VALUES ('', ?, 'output', ?, 0)",
        [reference, row[0]],
      );
    }
  }

  /// Exact filtered equality: the destination holds one freeze record per
  /// selected legacy row, and no other `spendable: false` record.
  Future<bool> _freezesCopied(List<List<Object?>> rows) async {
    final expected = [
      for (final row in rows) jsonEncode([row[0], '${row[1]}:${row[2]}']),
    ]..sort();
    final copied = [
      for (final row
          in await store.database
              .customSelect(
                'SELECT origin, reference FROM labels '
                'WHERE spendable = 0 ORDER BY origin, reference',
              )
              .get())
        jsonEncode([row.read<String>('origin'), row.read<String>('reference')]),
    ]..sort();
    return jsonEncode(expected) == jsonEncode(copied);
  }

  /// Exact filtered equality: the destination holds the selected rows and
  /// nothing else, in the same column order.
  Future<bool> _exactlyCopied(
    String table,
    String columns,
    List<List<Object?>> rows,
  ) async {
    final copied = await store.database
        .customSelect('SELECT $columns FROM $table ORDER BY $columns')
        .get();
    return jsonEncode(rows) ==
        jsonEncode(copied.map((row) => row.data.values.toList()).toList());
  }

  @override
  Future<Result<void, LegacyImportFailure>> initializeFresh() async {
    try {
      await store.database.customSelect('SELECT 1').get();
      await checkpoint?.call('fresh-schema');
      await store.database.transaction(() async {
        final ready = await receipt();
        if (ready case Ok(value: OwnerReadiness.initialized)) return;
        if (ready is! Ok<OwnerReadiness, LegacyImportFailure> ||
            ready.value != OwnerReadiness.pending) {
          throw const _Conflict();
        }
        await _requireEmpty();
        await checkpoint?.call('fresh-seeds');
        await store.database.customStatement(
          'INSERT INTO legacy_import_receipts (id) VALUES (?)',
          [labelsFreshReceipt],
        );
        await checkpoint?.call('fresh-receipt');
      });
      await checkpoint?.call('fresh-commit');
      return const Ok(null);
    } on _Conflict {
      return const Err(LegacyImportVerificationFailed());
    } on FileSystemException {
      return const Err(LegacyImportUnavailable());
    } on DriftRemoteException {
      return const Err(LegacyImportUnavailable());
    } on SqliteException {
      return const Err(LegacyImportUnavailable());
    }
  }

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> receipt() =>
      readLabelsReadiness(store.database);

  @override
  Future<Result<void, LegacyImportFailure>> close() async {
    try {
      await store.handle.close();
      return const Ok(null);
    } on Exception {
      return const Err(LegacyImportUnavailable());
    }
  }
}

final class _Conflict implements Exception {
  const _Conflict();
}

int? _validateSequence(
  List<Map<String, Object?>> sequence,
  List<Map<String, Object?>> count,
) {
  final rowCount = count.single['count'];
  final maximum = count.single['maximum'];
  if (rowCount is! int || maximum is! int) throw const _Conflict();
  if (sequence.isEmpty) {
    if (rowCount != 0) throw const _Conflict();
    return null;
  }
  if (sequence.length != 1) throw const _Conflict();
  final row = sequence.single;
  final value = row['seq'];
  if (row['kind'] != 'integer' ||
      value is! int ||
      value < 0 ||
      value < maximum) {
    throw const _Conflict();
  }
  return value;
}

const _sequenceSql =
    "SELECT seq, typeof(seq) AS kind FROM sqlite_sequence WHERE name = 'labels'";
const _maximumSql =
    'SELECT COUNT(*) AS count, COALESCE(MAX(CASE WHEN id > 0 THEN id ELSE 0 END),0) AS maximum FROM labels';

int? readLegacyLabelsSequence(Database source) => _validateSequence(
  source
      .select(_sequenceSql)
      .map((row) => Map<String, Object?>.from(row))
      .toList(),
  source
      .select(_maximumSql)
      .map((row) => Map<String, Object?>.from(row))
      .toList(),
);

Future<int?> readLabelsSequence(LabelsDatabase database) async =>
    _validateSequence(
      (await database.customSelect(_sequenceSql).get())
          .map((row) => row.data)
          .toList(),
      (await database.customSelect(_maximumSql).get())
          .map((row) => row.data)
          .toList(),
    );
