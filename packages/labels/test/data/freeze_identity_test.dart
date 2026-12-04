import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels_table.dart';
import 'package:labels/src/data/drift_labels_repository.dart';
import 'package:labels/src/data/labels_freeze_store.dart';
import 'package:labels/src/domain/new_label.dart';
import 'package:labels/src/domain/primitive/label_type.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

import '../support/labels_test_database.dart';

void main() {
  late LabelsTestDatabase db;
  late LabelsFreezeStore freezes;
  late DriftLabelsRepository labels;

  setUp(() {
    db = LabelsTestDatabase(NativeDatabase.memory());
    freezes = LabelsFreezeStore(database: db);
    labels = DriftLabelsRepository(database: db);
  });

  tearDown(() => db.close());

  final txId = 'a' * 64;
  final reference = '$txId:0';
  final outpoint = (txId: txId, vout: 0);

  Future<List<FrozenOutpoint>> frozen() async =>
      switch (await freezes.readAll()) {
        Ok(:final value) => value,
        Err(:final failure) => fail('Unexpected ${failure.logCode}'),
      };

  Future<void> freeze(String origin) async {
    final result = await freezes.freeze([
      FrozenOutpoint(outpoint, origin: origin),
    ]);
    expect(result, isA<Ok<void, SyncFailure>>());
  }

  Future<int> annotate(String text, {String? origin}) async {
    final stored = await labels.store(
      NewLabel(
        type: LabelType.output,
        reference: reference,
        label: text,
        origin: origin,
      ),
    );
    return stored.id;
  }

  group('trashing a label', () {
    test('keeps the freeze its row carried as a blank marker', () async {
      final id = await annotate('rent', origin: 'wallet');
      await freeze('wallet');

      await labels.trash(id);

      expect(await frozen(), [FrozenOutpoint(outpoint, origin: 'wallet')]);
      expect(await labels.fetchByReference(reference), isEmpty);
      expect(await labels.fetchAll(), isEmpty);
      final rows = await db.select(db.labelsTable).get();
      expect(rows.single.label, isEmpty);
      expect(rows.single.spendable, isFalse);
    });

    test('of a blank freeze marker is a no-op', () async {
      await freeze('wallet');
      final marker = (await db.select(db.labelsTable).get()).single;

      await labels.trash(marker.id);

      expect(await frozen(), [FrozenOutpoint(outpoint, origin: 'wallet')]);
      expect(await labels.fetchById(marker.id), isNull);
    });

    test('of an unfrozen label deletes it', () async {
      final id = await annotate('rent', origin: 'wallet');

      await labels.trash(id);

      expect(await db.select(db.labelsTable).get(), isEmpty);
    });

    test('of a label frozen by another wallet keeps that freeze', () async {
      final id = await annotate('rent', origin: 'one');
      await freeze('one');
      await freeze('two');

      await labels.trash(id);

      expect((await frozen()).toSet(), {
        FrozenOutpoint(outpoint, origin: 'one'),
        FrozenOutpoint(outpoint, origin: 'two'),
      });
    });
  });

  group('label identity', () {
    test('includes the type', () async {
      final output = await labels.store(
        NewLabel(
          type: LabelType.output,
          reference: reference,
          label: 'same',
          origin: 'wallet',
        ),
      );
      final input = await labels.store(
        NewLabel(
          type: LabelType.input,
          reference: reference,
          label: 'same',
          origin: 'wallet',
        ),
      );

      expect(input.id, isNot(output.id));
      final rows = await db.select(db.labelsTable).get();
      expect(rows.map((row) => row.type).toSet(), {
        LabelTypeColumn.output,
        LabelTypeColumn.input,
      });
    });

    test('stores a missing origin as the empty string and reads it back as '
        'absent', () async {
      await annotate('rent');
      await annotate('rent');

      final rows = await db.select(db.labelsTable).get();
      expect(rows.single.origin, '');
      expect((await labels.fetchAll()).single.origin, isNull);
    });
  });

  group('a freeze write', () {
    test('fails when the fact was not stored', () async {
      await db.customStatement(
        'CREATE TRIGGER drop_inserts BEFORE INSERT ON labels '
        'BEGIN SELECT RAISE(IGNORE); END',
      );

      final result = await freezes.freeze([
        FrozenOutpoint(outpoint, origin: 'wallet'),
      ]);

      expect(result, isA<Err<void, SyncFailure>>());
      expect(await db.select(db.labelsTable).get(), isEmpty);
    });

    test('is idempotent for an attribution already frozen', () async {
      await freeze('wallet');
      await freeze('wallet');

      expect(await frozen(), [FrozenOutpoint(outpoint, origin: 'wallet')]);
      expect(await db.select(db.labelsTable).get(), hasLength(1));
    });
  });
}
