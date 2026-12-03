import 'package:drift/drift.dart';

import '../../labels_table.dart';
import 'labels_database.drift.dart';
import 'labels_database.steps.dart';

class LegacyImportReceipts extends Table {
  TextColumn get id => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [LabelsTable, LegacyImportReceipts])
class LabelsDatabase extends $LabelsDatabase {
  LabelsDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await transaction(() async {
        for (final table in allTables) {
          final exists = await customSelect(
            'SELECT 1 FROM sqlite_master WHERE type = ? AND name = ?',
            variables: [
              const Variable('table'),
              Variable(table.actualTableName),
            ],
          ).getSingleOrNull();
          if (exists == null) await m.createTable(table);
        }
      });
    },
    onUpgrade: stepByStep(
      from1To2: (m, schema) async {
        // One transaction: an interrupted upgrade leaves a usable v1 database
        // and the next open retries from the beginning.
        await transaction(() async {
          // v1 kept freezes in a `frozen_utxos` table. They become textless
          // output records carrying BIP329 `spendable: false`: the freeze is
          // still the same fact, now expressed where BIP329 already says it.
          // The labels table is recreated because its old unique key
          // (label, reference) cannot hold one attribution per origin.
          final sequence = await customSelect(
            "SELECT seq FROM sqlite_sequence WHERE name = 'labels'",
          ).getSingleOrNull();
          await customStatement('ALTER TABLE "labels" RENAME TO "labels_v1"');
          await m.createTable(schema.labels);
          await customStatement(
            'INSERT INTO "labels" ("id", "label", "reference", "type", '
            '"origin", "spendable") SELECT "id", "label", "reference", "type", '
            '"origin", NULL FROM "labels_v1"',
          );
          // A textless row with the same attribution is not an annotation: it
          // only marks the freeze, so it can take the flag. Any other label
          // text stays on its own row.
          await customStatement(
            "INSERT INTO \"labels\" (\"label\", \"reference\", \"type\", "
            "\"origin\", \"spendable\") SELECT '', \"tx_id\" || ':' || "
            "\"vout\", 'output', \"wallet_id\", 0 FROM \"frozen_utxos\" "
            'WHERE true ON CONFLICT ("label", "reference", "origin") DO UPDATE SET '
            '"spendable" = 0',
          );
          await customStatement('DROP TABLE "labels_v1"');
          await customStatement('DROP TABLE "frozen_utxos"');
          // AUTOINCREMENT sequence survives the table recreation: a deleted
          // high-water mark must never be handed out again, and the ids the
          // appended freezes just took must never be handed out either.
          if (sequence case final row?) {
            final highWater = await customSelect(
              'SELECT MAX(?, COALESCE((SELECT MAX(id) FROM labels), 0)) '
              'AS seq',
              variables: [Variable.withInt(row.read<int>('seq'))],
            ).getSingle();
            await customStatement(
              "DELETE FROM sqlite_sequence WHERE name = 'labels'",
            );
            await customStatement(
              "INSERT INTO sqlite_sequence (name,seq) VALUES ('labels',?)",
              [highWater.read<int>('seq')],
            );
          }
        });
      },
    ),
  );
}
