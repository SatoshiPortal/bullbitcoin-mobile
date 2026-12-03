// dart format width=80
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/src/data/labels_database.dart';
import 'package:sqlite3/sqlite3.dart';

import 'generated/schema.dart';
import 'generated/schema_v1.dart' as v1;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  group('simple database migrations', () {
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = LabelsDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('v1 freezes become BIP329 spendable:false output records', () async {
    final schema = await verifier.schemaAt(1);
    final old = v1.DatabaseAtV1(schema.newConnection());
    await old.customStatement(
      'INSERT INTO labels (id, label, reference, type, origin) VALUES '
      "(1, 'exact', 'ref', 'tx', NULL),"
      "(2, '', 'txB:1', 'output', 'w1'),"
      "(7, 'other', 'same', 'unknown-future-type', 'wpkh([aabbccdd/84h/0h/0h])')",
    );
    await old.customStatement(
      'INSERT INTO frozen_utxos (wallet_id, tx_id, vout) VALUES '
      "('w1', 'txA', 0),"
      "('w2', 'txA', 0),"
      "('w1', 'txB', 1),"
      "('', 'txC', 2)",
    );
    // Deleted labels leave a high-water mark that must survive recreation.
    await old.customStatement(
      "UPDATE sqlite_sequence SET seq = 40 WHERE name = 'labels'",
    );
    await old.close();

    final db = LabelsDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 2);

    final rows = await db
        .customSelect(
          'SELECT id, label, reference, type, origin, spendable '
          'FROM labels ORDER BY id',
        )
        .get();
    final annotations = rows.where(
      (row) => row.read<int?>('spendable') == null,
    );
    expect(annotations.map((row) => row.data), [
      {
        'id': 1,
        'label': 'exact',
        'reference': 'ref',
        'type': 'tx',
        'origin': null,
        'spendable': null,
      },
      {
        'id': 7,
        'label': 'other',
        'reference': 'same',
        'type': 'unknown-future-type',
        'origin': 'wpkh([aabbccdd/84h/0h/0h])',
        'spendable': null,
      },
    ]);
    final freezes = rows.where((row) => row.read<int?>('spendable') == 0);
    expect(
      {
        for (final row in freezes)
          (row.read<String>('reference'), row.read<String?>('origin')),
      },
      {('txA:0', 'w1'), ('txA:0', 'w2'), ('txB:1', 'w1'), ('txC:2', '')},
    );
    // The textless row that already attributed the freeze takes the flag; no
    // duplicate row is created for it.
    expect(freezes, hasLength(4));
    expect(freezes.singleWhere((row) => row.read<int>('id') == 2).data, {
      'id': 2,
      'label': '',
      'reference': 'txB:1',
      'type': 'output',
      'origin': 'w1',
      'spendable': 0,
    });
    expect(
      await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE name = 'frozen_utxos'",
          )
          .get(),
      isEmpty,
    );

    final sequence = await db
        .customSelect("SELECT seq FROM sqlite_sequence WHERE name = 'labels'")
        .getSingle();
    final maxId = await db
        .customSelect('SELECT MAX(id) AS id FROM labels')
        .getSingle();
    // The deleted high-water survives, and appended freeze ids never lower it.
    expect(sequence.read<int>('seq'), greaterThanOrEqualTo(40));
    expect(
      sequence.read<int>('seq'),
      greaterThanOrEqualTo(maxId.read<int>('id')),
    );
    await db.customStatement(
      "INSERT INTO labels (label, reference, type) "
      "VALUES ('next', 'next', 'tx')",
    );
    final after = await db
        .customSelect("SELECT id FROM labels WHERE label = 'next'")
        .getSingle();
    expect(after.read<int>('id'), sequence.read<int>('seq') + 1);
    await db.close();

    // Reopening a v2 database does not run the upgrade again.
    final again = LabelsDatabase(schema.newConnection());
    expect(
      await again.customSelect('SELECT id FROM labels ORDER BY id').get(),
      hasLength(7),
    );
    final version = await again.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, 2);
    await again.close();
  });

  test(
    'appended freeze ids never lower the reconstruction high-water',
    () async {
      final schema = await verifier.schemaAt(1);
      final old = v1.DatabaseAtV1(schema.newConnection());
      await old.customStatement(
        'INSERT INTO labels (id, label, reference, type, origin) VALUES '
        "(1, 'exact', 'ref', 'tx', NULL),"
        "(2, '', 'txB:1', 'output', 'w1')",
      );
      await old.customStatement(
        'INSERT INTO frozen_utxos (wallet_id, tx_id, vout) VALUES '
        "('w1', 'txA', 0),"
        "('w2', 'txA', 0)",
      );
      // The old sequence sits below the ids the migrated freezes will take.
      await old.customStatement(
        "UPDATE sqlite_sequence SET seq = 2 WHERE name = 'labels'",
      );
      await old.close();
      final db = LabelsDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 2);
      final sequence = await db
          .customSelect("SELECT seq FROM sqlite_sequence WHERE name = 'labels'")
          .getSingle();
      final maxId = await db
          .customSelect('SELECT MAX(id) AS id FROM labels')
          .getSingle();
      expect(maxId.read<int>('id'), 4);
      expect(sequence.read<int>('seq'), 4);
      await db.customStatement(
        "INSERT INTO labels (label, reference, type) "
        "VALUES ('next', 'next', 'tx')",
      );
      final after = await db
          .customSelect("SELECT id FROM labels WHERE label = 'next'")
          .getSingle();
      expect(after.read<int>('id'), 5);
      await db.close();
    },
  );
  test('an interrupted upgrade rolls back and a later open retries', () async {
    final dir = Directory.systemTemp.createTempSync('labels-migration-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/labels.sqlite');

    final old = v1.DatabaseAtV1(NativeDatabase(file));
    await old.customStatement(
      'INSERT INTO labels (id, label, reference, type, origin) VALUES '
      "(3, 'kept', 'kept', 'tx', NULL),"
      "(9223372036854775807, 'ceiling', 'ceiling', 'tx', NULL)",
    );
    await old.customStatement(
      'INSERT INTO frozen_utxos (wallet_id, tx_id, vout) '
      "VALUES ('w1', 'frozen', 0)",
    );
    await old.close();

    final failing = LabelsDatabase(NativeDatabase(file));
    await expectLater(
      failing.customSelect('SELECT * FROM labels').get(),
      throwsA(isA<SqliteException>()),
    );
    await failing.close();

    // The failing transaction left the published v1 database untouched.
    final raw = sqlite3.open(file.path);
    try {
      expect(raw.userVersion, 1);
      expect(
        raw.select(
          "SELECT name FROM sqlite_master WHERE name = 'frozen_utxos'",
        ),
        isNotEmpty,
      );
      expect(raw.select('SELECT COUNT(*) AS c FROM labels').first['c'], 2);
      expect(
        raw
            .select("SELECT seq FROM sqlite_sequence WHERE name = 'labels'")
            .first['seq'],
        9223372036854775807,
      );
      raw.execute('DELETE FROM labels WHERE id = 9223372036854775807');
      raw.execute("UPDATE sqlite_sequence SET seq = 12 WHERE name = 'labels'");
    } finally {
      raw.close();
    }

    final retried = LabelsDatabase(NativeDatabase(file));
    final frozen = await retried
        .customSelect(
          'SELECT reference, origin, spendable FROM labels '
          'WHERE spendable = 0',
        )
        .get();
    expect(frozen.map((row) => row.data), [
      {'reference': 'frozen:0', 'origin': 'w1', 'spendable': 0},
    ]);
    expect(
      await retried
          .customSelect(
            "SELECT name FROM sqlite_master WHERE name = 'frozen_utxos'",
          )
          .get(),
      isEmpty,
    );
    final retriedSequence = await retried
        .customSelect("SELECT seq FROM sqlite_sequence WHERE name = 'labels'")
        .getSingle();
    // The old high-water is restored even though the freeze row got a low id.
    expect(retriedSequence.read<int>('seq'), 12);
    await retried.close();
  });
}
