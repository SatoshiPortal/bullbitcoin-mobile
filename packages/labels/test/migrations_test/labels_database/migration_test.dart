// dart format width=80
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/src/data/labels_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// The Labels schema has never been published: `packages/labels` is absent
/// from the last released `main` (v6.15.0). Its only version is therefore the
/// one created here, and the app imports the legacy `frozen_utxos` rows into
/// it instead of upgrading an earlier Labels database.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<int> userVersion(GeneratedDatabase database) async {
    final row = await database.customSelect('PRAGMA user_version').getSingle();
    return row.data.values.single! as int;
  }

  Future<Set<String>> tables(GeneratedDatabase database) async => {
    for (final row
        in await database
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get())
      row.read<String>('name'),
  };

  test('a fresh database is created at the current v1 schema', () async {
    final database = LabelsDatabase(NativeDatabase.memory());
    // The self-check opens the database, runs the create strategy and fails on
    // any difference between the tables and the drift definitions.
    await database.validateDatabaseSchema();

    expect(await userVersion(database), 1);
    final created = await tables(database);
    expect(created, containsAll(['labels', 'legacy_import_receipts']));
    // The freeze lives in the labels table; no earlier store survives.
    expect(created, isNot(contains('frozen_utxos')));
    await database.close();
  });

  test('a freeze keeps one row per attribution beside annotations', () async {
    final database = LabelsDatabase(NativeDatabase.memory());
    await database.validateDatabaseSchema();
    await database.customStatement(
      'INSERT INTO labels (label, reference, type, origin, spendable) VALUES '
      "('', 'tx:0', 'output', 'w1', 0),"
      "('memo', 'tx:0', 'output', 'w1', NULL),"
      "('', 'tx:0', 'output', 'w2', 0),"
      "('', 'tx:0', 'output', '', 0)",
    );
    // The import rewrites the textless row of the same attribution in place:
    // the freeze replaces it instead of adding a second one.
    await database.customStatement(
      'INSERT OR REPLACE INTO labels '
      '(label, reference, type, origin, spendable) '
      "VALUES ('', 'tx:0', 'output', 'w1', 0)",
    );

    final rows = await database
        .customSelect(
          'SELECT label, origin, spendable FROM labels ORDER BY origin, label',
        )
        .get();
    expect(rows.map((row) => row.data), [
      {'label': '', 'origin': '', 'spendable': 0},
      {'label': '', 'origin': 'w1', 'spendable': 0},
      {'label': 'memo', 'origin': 'w1', 'spendable': null},
      {'label': '', 'origin': 'w2', 'spendable': 0},
    ]);
    await database.close();
  });

  test('reopening a created database keeps its schema and rows', () async {
    final directory = Directory.systemTemp.createTempSync('labels-create-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/labels.sqlite');

    final created = LabelsDatabase(NativeDatabase(file));
    await created.validateDatabaseSchema();
    await created.customStatement(
      'INSERT INTO labels (label, reference, type, origin, spendable) '
      "VALUES ('', 'kept:0', 'output', 'w', 0)",
    );
    await created.close();

    final reopened = LabelsDatabase(NativeDatabase(file));
    await reopened.validateDatabaseSchema();
    expect(await userVersion(reopened), 1);
    expect(
      await reopened.customSelect('SELECT reference FROM labels').get(),
      hasLength(1),
    );
    await reopened.close();
  });

  test('a creation interrupted between tables is completed on open', () async {
    final directory = Directory.systemTemp.createTempSync('labels-create-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/labels.sqlite');

    // A complete definitions source, for the exact labels DDL.
    final reference = LabelsDatabase(NativeDatabase.memory());
    await reference.validateDatabaseSchema();
    final labelsSql =
        (await reference
                .customSelect(
                  "SELECT sql FROM sqlite_master WHERE type = 'table' "
                  "AND name = 'labels'",
                )
                .getSingle())
            .read<String>('sql');
    await reference.close();

    // What a crash after the first table leaves behind: no user version, one
    // table, no receipts yet.
    final raw = sqlite3.open(file.path);
    try {
      raw.execute(labelsSql);
      raw.userVersion = 0;
    } finally {
      raw.close();
    }

    final database = LabelsDatabase(NativeDatabase(file));
    await database.validateDatabaseSchema();
    expect(await userVersion(database), 1);
    expect(await tables(database), contains('legacy_import_receipts'));
    await database.close();
  });
}
