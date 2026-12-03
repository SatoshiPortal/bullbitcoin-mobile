import 'package:drift/drift.dart';
import 'package:labels/labels_table.dart';
import 'package:labels/labels_table.drift.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

import 'labels_freeze_store.drift.dart';

/// User freezes in the encrypted Labels store, kept as the BIP329 fact that
/// already carries them: an output record with `spendable: false`.
///
/// A textless record is a freeze-only row; its [LabelsTable.origin] column
/// holds the freezing wallet id (the same attribution `FrozenOutpoint.origin`
/// carries), so one outpoint keeps one row per attribution. Annotated output
/// labels stay on their own row and are never rewritten by a freeze.
///
/// Sync reads and changes freezes through this port from the foreground; its
/// queue orders every live change. A database that cannot be opened, read or
/// written is an [Err], never an empty list.
@DriftAccessor(tables: [LabelsTable])
class LabelsFreezeStore extends DatabaseAccessor<GeneratedDatabase>
    with $LabelsFreezeStoreMixin
    implements FreezeStorePort {
  LabelsFreezeStore({required GeneratedDatabase database}) : super(database);

  static String referenceOf(Outpoint outpoint) =>
      '${outpoint.txId}:${outpoint.vout}';

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() async {
    try {
      return Ok(await transaction(_rows));
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) async {
    try {
      await batch(
        (changes) => changes.insertAll(labelsTable, [
          for (final row in rows)
            LabelsTableCompanion.insert(
              label: '',
              reference: referenceOf(row.outpoint),
              type: LabelTypeColumn.output,
              origin: Value(row.origin),
              spendable: const Value(false),
            ),
        ], mode: InsertMode.insertOrIgnore),
      );
      return const Ok(null);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async {
    try {
      await batch((changes) {
        for (final outpoint in outpoints) {
          // Every attribution: a coin shown frozen is always unfreezable.
          // Annotated rows are left alone; only freeze-only rows carry the
          // `spendable: false` flag.
          changes.deleteWhere(
            labelsTable,
            (row) =>
                row.reference.equals(referenceOf(outpoint)) &
                row.type.equalsValue(LabelTypeColumn.output) &
                row.spendable.equals(false),
          );
        }
      });
      return const Ok(null);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  Future<List<FrozenOutpoint>> _rows() async {
    final query = select(labelsTable)
      ..where((row) => row.spendable.equals(false))
      ..orderBy([
        (row) => OrderingTerm.asc(row.reference),
        (row) => OrderingTerm.asc(row.origin),
      ]);
    return [
      for (final row in await query.get())
        FrozenOutpoint(_outpoint(row.reference), origin: row.origin ?? ''),
    ];
  }

  static Outpoint _outpoint(String reference) {
    final parts = reference.split(':');
    if (parts.length != 2) {
      throw const FormatException('Invalid frozen outpoint reference');
    }
    final vout = int.parse(parts[1]);
    if (vout < 0) throw const FormatException('Negative frozen output index');
    return (txId: parts[0], vout: vout);
  }
}
