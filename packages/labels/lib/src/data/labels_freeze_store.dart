import 'package:drift/drift.dart';
import 'package:labels/labels_table.dart';
import 'package:labels/labels_table.drift.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';

import 'labels_freeze_store.drift.dart';

/// User freezes in the encrypted Labels store, kept as the BIP329 fact that
/// already carries them: an output record with `spendable: false`.
///
/// The flag alone is the freeze, whatever the record's text. Freezing an
/// outpoint that already has output records sets the flag on them in place, so
/// an annotated output keeps its label and becomes frozen; a textless record is
/// added only when no output record carries that attribution. The
/// [LabelsTable.origin] column holds the freezing wallet id (the same
/// attribution `FrozenOutpoint.origin` carries), so one outpoint keeps one row
/// per attribution.
///
/// Unfreezing lifts the flag from real output labels, which keep their text and
/// identity, and deletes only a textless freeze marker, which is purely
/// technical. Sync reads and changes freezes through this port from the
/// foreground; its queue orders every live change. A database that cannot be
/// opened, read or written is an [Err], never an empty list.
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
      await transaction(() async {
        for (final row in rows) {
          final reference = referenceOf(row.outpoint);
          // The freeze is the BIP329 flag, not a second row: an existing
          // output record keeps its text and takes `spendable: false`.
          final updated =
              await (update(labelsTable)..where(
                    (label) =>
                        label.reference.equals(reference) &
                        label.type.equalsValue(LabelTypeColumn.output) &
                        _attributionOf(label, row.origin),
                  ))
                  .write(const LabelsTableCompanion(spendable: Value(false)));
          if (updated > 0) continue;
          // No output record carries this attribution yet: the freeze keeps
          // its own textless row so the attribution survives export. An
          // existing marker already is the freeze; nothing else is inserted.
          await into(labelsTable).insert(
            LabelsTableCompanion.insert(
              label: '',
              reference: reference,
              type: LabelTypeColumn.output,
              origin: Value(row.origin),
              spendable: const Value(false),
            ),
            onConflict: DoUpdate(
              (old) => const LabelsTableCompanion(spendable: Value(false)),
              target: [
                labelsTable.label,
                labelsTable.reference,
                labelsTable.type,
                labelsTable.origin,
              ],
            ),
          );
        }
        // Verify the facts exist: a freeze reported as written must be
        // readable, never a silently ignored insert.
        for (final row in rows) {
          final stored =
              await (select(labelsTable)..where(
                    (label) =>
                        label.reference.equals(referenceOf(row.outpoint)) &
                        label.type.equalsValue(LabelTypeColumn.output) &
                        label.origin.equals(row.origin) &
                        label.spendable.equals(false),
                  ))
                  .get();
          if (stored.isEmpty) throw const _FreezeNotStored();
        }
      });
      return const Ok(null);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) async {
    try {
      await transaction(() async {
        for (final outpoint in outpoints) {
          final reference = referenceOf(outpoint);
          // A textless `spendable: false` row is the freeze marker itself and
          // carries nothing else, so it goes away with the freeze.
          await (delete(labelsTable)..where(
                (row) =>
                    row.reference.equals(reference) &
                    row.type.equalsValue(LabelTypeColumn.output) &
                    row.spendable.equals(false) &
                    row.label.equals(''),
              ))
              .go();
          // A real output label keeps its text and identity; only the flag is
          // lifted, back to saying nothing about spendability.
          await (update(labelsTable)..where(
                (row) =>
                    row.reference.equals(reference) &
                    row.type.equalsValue(LabelTypeColumn.output) &
                    row.spendable.equals(false) &
                    row.label.equals('').not(),
              ))
              .write(const LabelsTableCompanion(spendable: Value<bool?>(null)));
        }
      });
      return const Ok(null);
    } on Exception {
      return const Err(SyncStorageFailure());
    }
  }

  /// The attribution of a freeze: its own wallet's records, or the unattributed
  /// ones (a legacy freeze kept without a wallet), stored with the empty origin.
  static Expression<bool> _attributionOf(
    $LabelsTableTable label,
    String origin,
  ) => label.origin.equals(origin);

  Future<List<FrozenOutpoint>> _rows() async {
    final query = select(labelsTable)
      ..where((row) => row.spendable.equals(false))
      ..orderBy([
        (row) => OrderingTerm.asc(row.reference),
        (row) => OrderingTerm.asc(row.origin),
      ]);
    final rows = <FrozenOutpoint>[];
    final seen = <FrozenOutpoint>{};
    for (final row in await query.get()) {
      // Several annotated rows of one attribution can carry the flag; the
      // freeze itself is one fact per outpoint and attribution.
      final frozen = FrozenOutpoint(
        _outpoint(row.reference),
        origin: row.origin,
      );
      if (seen.add(frozen)) rows.add(frozen);
    }
    return rows;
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

final class _FreezeNotStored implements Exception {
  const _FreezeNotStored();
}
