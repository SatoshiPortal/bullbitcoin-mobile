import 'dart:io';

import 'package:drift/drift.dart' show Variable;

import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinLabelsPort;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:labels/labels.dart';
import 'package:labels/setup.dart';
import 'package:labels/testing.dart' show createLabelsForTesting;
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:labels/src/data/labels_import.dart';
import 'package:labels/src/data/labels_store.dart';
import 'package:labels/src/data/labels_freeze_store.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late DatabaseKeys keys;
  late NativeFileGate gate;
  late ExclusiveAdmission admission;
  late PreparedOwner owner;
  Future<void> Function(String)? checkpoint;

  File destination() => File('${directory.path}/labels.sqlite');
  LegacySource source() =>
      LegacySource(File('${directory.path}/legacy.sqlite'), 16);
  LabelsImport participant() => createLabelsImportForTesting(
    file: destination(),
    keys: keys,
    checkpoint: (point) async => checkpoint?.call(point),
  );

  setUp(() async {
    checkpoint = null;
    directory = await Directory.systemTemp.createTemp('labels-import-');
    FakeSecureStoragePlatform().install();
    keys = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => directory.path,
    ).databaseKeys(module: 'labels');
    gate = NativeFileGate(File('${directory.path}/gate'));
    admission = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final prepared = await participant().prepare(admission, OwnerOrigin.legacy);
    expect(prepared, isA<Ok>());
    owner = (prepared as Ok<PreparedOwner, LegacyImportFailure>).value;
    expect(
      await owner.receipt(),
      isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
        (r) => r.value,
        'pending schema',
        OwnerReadiness.pending,
      ),
    );
  });
  tearDown(() async {
    expect(await owner.close(), isA<Ok>());
    await admission.close();
    await LifecycleAdmission.retryQuarantined();
    await directory.delete(recursive: true);
  });

  // Descriptor-origin wallet ids as published in `wallet_metadatas`, the same
  // identity space labels and freezes attribute.
  const mainnet = 'wpkh([00000001/84h/0h/0h])';
  const testnet = 'wpkh([00000002/84h/1h/0h])';
  const regtest = 'wpkh([00000003/84h/1h/0h]):regtest';
  const contradictory = 'wpkh([00000004/84h/1h/0h])';
  const absent = 'wpkh([0000000f/84h/0h/0h])';

  void legacy({
    bool empty = false,
    Object? sequence = 99,
    bool duplicateSequence = false,
    void Function(Database db)? extend,
  }) {
    final db = sqlite3.open(source().file.path);
    db.execute(
      'CREATE TABLE wallet_metadatas(id TEXT PRIMARY KEY NOT NULL,network TEXT NOT NULL,xpub TEXT NOT NULL)',
    );
    db.execute(
      'CREATE TABLE labels(id INTEGER PRIMARY KEY AUTOINCREMENT,label TEXT NOT NULL,reference TEXT NOT NULL,type TEXT NOT NULL,origin TEXT,UNIQUE(label,reference))',
    );
    db.execute(
      'CREATE TABLE frozen_utxos(wallet_id TEXT NOT NULL,tx_id TEXT NOT NULL,vout INTEGER NOT NULL,PRIMARY KEY(wallet_id,tx_id,vout))',
    );
    db.execute(
      "INSERT INTO wallet_metadatas VALUES ('$mainnet','bitcoinMainnet','xpub-main'),('$testnet','bitcoinTestnet','tpub-test'),('$regtest','bitcoinRegtest','tpub-reg'),('$contradictory','bitcoinMainnet','tpub-contradiction')",
    );
    if (!empty) {
      db.execute(
        "INSERT INTO labels VALUES (4,'exact label','same-reference','unknown-future-type',NULL),(7,'other label','same-reference','tx','$mainnet')",
      );
      db.execute(
        "INSERT INTO frozen_utxos VALUES ('$mainnet','frozen-tx',2),('$absent','frozen-tx',2)",
      );
    }
    extend?.call(db);
    db.execute("DELETE FROM sqlite_sequence WHERE name='labels'");
    if (sequence != null) {
      db.execute("INSERT INTO sqlite_sequence VALUES ('labels',?)", [sequence]);
      if (duplicateSequence) {
        db.execute("INSERT INTO sqlite_sequence VALUES ('labels',?)", [
          sequence,
        ]);
      }
    }
    db.userVersion = 16;
    db.close();
  }

  Future<LabelsStore> store() async {
    final opened = await LabelsStore.open(
      destination(),
      admission,
      existing: true,
      testingKeys: keys,
    );
    return (opened as Ok<LabelsStore, DatabaseOpenFailure>).value;
  }

  test('copies coherent labels and freezes with origins and deleted high-water', () async {
    legacy();
    expect(await owner.importLegacy(source()), isA<Ok>());
    final current = await store();
    final old = sqlite3.open(source().file.path, mode: OpenMode.readOnly);
    try {
      final storedLabels = await current.database
          .customSelect(
            'SELECT id, label, reference, type, origin FROM labels '
            'WHERE spendable IS NULL ORDER BY 1',
          )
          .get();
      expect(
        storedLabels.map((row) => row.data.values.toList()).toList(),
        old
            .select(
              'SELECT id, label, reference, type, origin FROM labels '
              'ORDER BY 1',
            )
            // The destination stores an unattributed origin as ''.
            .map((row) => [for (final value in row.values) value ?? ''])
            .toList(),
      );
      final storedFreezes = await current.database
          .customSelect(
            'SELECT origin, reference FROM labels WHERE spendable = 0 '
            'ORDER BY origin, reference',
          )
          .get();
      expect(
        storedFreezes
            .map(
              (row) => [
                row.read<String>('origin'),
                row.read<String>('reference'),
              ],
            )
            .toList(),
        old
            .select(
              "SELECT wallet_id, tx_id || ':' || vout AS reference "
              'FROM frozen_utxos ORDER BY wallet_id, reference',
            )
            .map((row) => [row['wallet_id'], row['reference']])
            .toList(),
      );
      expect(await readLabelsSequence(current.database), 99);
      final labels = createLabelsForTesting(
        database: current.database,
        listAttributedFreezes: () => fail('Unexpected freeze read'),
        freezeAttributedOutpoints: (_) => fail('Unexpected freeze'),
        openWallet: (_) async => throw StateError('Wallet must remain lazy'),
      );
      final freezes = labels.freezes;
      final frozen = await freezes.readAll();
      expect(
        frozen,
        isA<Ok<List<FrozenOutpoint>, SyncFailure>>().having(
          (r) => r.value.map((row) => row.origin).toSet(),
          'both origins',
          {mainnet, absent},
        ),
      );
      expect(await freezes.unfreeze([(txId: 'frozen-tx', vout: 2)]), isA<Ok>());
      expect(
        (await freezes.readAll() as Ok<List<FrozenOutpoint>, SyncFailure>)
            .value,
        isEmpty,
      );
      await current.database.customStatement(
        "INSERT INTO labels(label,reference,type) VALUES ('next','next','tx')",
      );
      expect(
        (await current.database
                .customSelect("SELECT id FROM labels WHERE reference='next'")
                .getSingle())
            .read<int>('id'),
        100,
      );
    } finally {
      old.close();
      await current.handle.close();
    }
  });

  test('partitions labels and freezes through the shared wallet classification', () async {
    legacy(
      extend: (db) {
        db.execute(
          "INSERT INTO labels VALUES "
          "(11,'testnet label','testnet-reference','tx','$testnet'),"
          "(12,'regtest label','regtest-reference','tx','$regtest'),"
          "(13,'quarantined label','quarantined-reference','tx','$contradictory'),"
          "(14,'absent label','absent-reference','tx','$absent'),"
          "(15,'unattributed label','unattributed-reference','tx','')",
        );
        db.execute(
          "INSERT INTO frozen_utxos VALUES "
          "('$testnet','frozen-testnet',0),"
          "('$regtest','frozen-regtest',0),"
          "('$contradictory','frozen-quarantined',0),"
          "('','frozen-unattributed',0)",
        );
      },
    );
    final before = await source().file.readAsBytes();
    expect(await owner.importLegacy(source()), isA<Ok>());
    expect(await source().file.readAsBytes(), before);
    final current = await store();
    try {
      // 7 source labels: 2 imported (global, admitted), 2 excluded
      // (testnet, regtest), 3 quarantined (contradictory, absent, empty).
      final importedLabels = await current.database
          .customSelect(
            'SELECT id, label, reference, type, origin FROM labels '
            'WHERE spendable IS NULL ORDER BY id',
          )
          .get();
      expect(importedLabels.map((row) => row.data), [
        {
          'id': 4,
          'label': 'exact label',
          'reference': 'same-reference',
          'type': 'unknown-future-type',
          'origin': '',
        },
        {
          'id': 7,
          'label': 'other label',
          'reference': 'same-reference',
          'type': 'tx',
          'origin': mainnet,
        },
      ]);
      // 6 source freezes: 4 imported (admitted, quarantined, absent, empty),
      // 2 excluded with their proven non-mainnet wallets.
      final importedFreezes = await current.database
          .customSelect(
            'SELECT origin, reference FROM labels WHERE spendable = 0 '
            'ORDER BY origin, reference',
          )
          .get();
      expect(importedFreezes.map((row) => row.data), [
        {'origin': '', 'reference': 'frozen-unattributed:0'},
        {'origin': mainnet, 'reference': 'frozen-tx:2'},
        {'origin': contradictory, 'reference': 'frozen-quarantined:0'},
        {'origin': absent, 'reference': 'frozen-tx:2'},
      ]);

      // The freeze store returns the unknown-wallet constraints even though
      // this owner database holds no wallet row for any origin.
      final frozen = await LabelsFreezeStore(database: current.database)
          .readAll();
      expect(
        frozen,
        isA<Ok<List<FrozenOutpoint>, SyncFailure>>().having(
          (r) => r.value.map((row) => row.origin).toSet(),
          'kept origins',
          {'', mainnet, contradictory, absent},
        ),
      );
      expect(
        await current.database
            .customSelect(
              "SELECT name FROM sqlite_master WHERE name = 'wallet_metadatas'",
            )
            .get(),
        isEmpty,
      );

      // The source high-water survives filtering; the next label is 100.
      expect(await readLabelsSequence(current.database), 99);
      expect(await owner.importLegacy(source()), isA<Ok>());
      expect(
        await current.database
            .customSelect('SELECT * FROM labels WHERE spendable IS NULL')
            .get(),
        hasLength(2),
      );
      expect(
        await current.database
            .customSelect('SELECT * FROM labels WHERE spendable = 0')
            .get(),
        hasLength(4),
      );
      await current.database.customStatement(
        "INSERT INTO labels(label,reference,type) VALUES ('next','next','tx')",
      );
      expect(
        (await current.database
                .customSelect("SELECT id FROM labels WHERE reference='next'")
                .getSingle())
            .read<int>('id'),
        100,
      );
    } finally {
      await current.handle.close();
    }
  });

  for (final sequence in <int?>[null, 0, 99, 9223372036854775807]) {
    test(
      'empty source preserves sequence $sequence without normalization',
      () async {
        legacy(empty: true, sequence: sequence);
        expect(await owner.importLegacy(source()), isA<Ok>());
        final current = await store();
        expect(await readLabelsSequence(current.database), sequence);
        expect(
          await current.database.customSelect('SELECT * FROM labels').get(),
          isEmpty,
        );
        if (sequence == 9223372036854775807) {
          await expectLater(
            current.database.customStatement(
              "INSERT INTO labels(label,reference,type) VALUES ('overflow','overflow','tx')",
            ),
            throwsA(isA<SqliteException>()),
          );
          expect(await readLabelsSequence(current.database), sequence);
        }
        await current.handle.close();
      },
    );
  }

  for (final sequence in <Object?>[null, -1, 6, 1.5, '99']) {
    test(
      'invalid nonempty source sequence $sequence rejects without receipt',
      () async {
        legacy(sequence: sequence);
        expect(await owner.importLegacy(source()), isA<Err>());
        final current = await store();
        expect(
          await current.database.customSelect('SELECT * FROM labels').get(),
          isEmpty,
        );
        expect(
          await current.database
              .customSelect('SELECT * FROM legacy_import_receipts')
              .get(),
          isEmpty,
        );
        expect(await readLabelsSequence(current.database), isNull);
        await current.handle.close();
      },
    );
  }

  test('duplicate source sequence is a conflict', () async {
    legacy(duplicateSequence: true);
    expect(await owner.importLegacy(source()), isA<Err>());
  });

  for (final fresh in [false, true]) {
    test(
      'empty used destination conflicts for ${fresh ? 'fresh' : 'import'}',
      () async {
        legacy();
        final current = await store();
        await current.database.customStatement(
          "INSERT INTO sqlite_sequence VALUES ('labels',123)",
        );
        expect(
          fresh
              ? await owner.initializeFresh()
              : await owner.importLegacy(source()),
          isA<Err>(),
        );
        expect(await readLabelsSequence(current.database), 123);
        expect(
          await current.database
              .customSelect('SELECT * FROM legacy_import_receipts')
              .get(),
          isEmpty,
        );
        await current.handle.close();
      },
    );
  }

  for (final sequence in <int?>[null, 0]) {
    test('fresh proof preserves unused sequence $sequence', () async {
      final current = await store();
      if (sequence != null) {
        await current.database.customStatement(
          "INSERT INTO sqlite_sequence VALUES ('labels',0)",
        );
      }
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await readLabelsSequence(current.database), sequence);
      expect(
        (await current.database
                .customSelect('SELECT id FROM legacy_import_receipts')
                .getSingle())
            .read<String>('id'),
        labelsFreshReceipt,
      );
      await current.handle.close();
    });
  }

  test(
    'failure after sequence restoration rolls back rows sequence and receipt',
    () async {
      legacy();
      checkpoint = (point) async {
        if (point == 'import-sequence') {
          throw const FileSystemException('injected checkpoint');
        }
      };
      expect(await owner.importLegacy(source()), isA<Err>());
      final current = await store();
      for (final table in ['labels', 'legacy_import_receipts']) {
        expect(
          await current.database.customSelect('SELECT * FROM $table').get(),
          isEmpty,
        );
      }
      expect(await readLabelsSequence(current.database), isNull);
      checkpoint = null;
      expect(await owner.importLegacy(source()), isA<Ok>());
      expect(await readLabelsSequence(current.database), 99);
      await current.handle.close();
    },
  );

  test(
    'a legacy freeze replaces its textless row and keeps annotations',
    () async {
      const tx = 'merged-tx';
      legacy(
        empty: true,
        extend: (db) {
          db.execute(
            'INSERT INTO labels VALUES '
            "(1,'','$tx:0','output','$mainnet'),"
            "(2,'memo','$tx:0','output','$mainnet')",
          );
          db.execute("INSERT INTO frozen_utxos VALUES ('$mainnet','$tx',0)");
        },
      );
      expect(await owner.importLegacy(source()), isA<Ok>());
      final current = await store();
      try {
        final rows = await current.database
            .customSelect(
              'SELECT label, reference, type, origin, spendable FROM labels '
              'ORDER BY label',
            )
            .get();
        expect(rows.map((row) => row.data), [
          {
            'label': '',
            'reference': '$tx:0',
            'type': 'output',
            'origin': mainnet,
            'spendable': 0,
          },
          {
            'label': 'memo',
            'reference': '$tx:0',
            'type': 'output',
            'origin': mainnet,
            'spendable': null,
          },
        ]);
        // One freeze row, and the annotation kept its own row.
        expect(
          rows.where((row) => row.read<int?>('spendable') == 0),
          hasLength(1),
        );
      } finally {
        await current.handle.close();
      }
    },
  );
  test(
    'a legacy freeze flags its annotated label and keeps the text',
    () async {
      const tx = 'annotated-tx';
      legacy(
        empty: true,
        extend: (db) {
          db.execute(
            'INSERT INTO labels VALUES '
            "(1,'rent','$tx:0','output','$mainnet')",
          );
          db.execute("INSERT INTO frozen_utxos VALUES ('$mainnet','$tx',0)");
        },
      );
      expect(await owner.importLegacy(source()), isA<Ok>());
      final current = await store();
      try {
        final rows = await current.database
            .customSelect(
              'SELECT label, spendable FROM labels WHERE reference = ?',
              variables: [Variable('$tx:0')],
            )
            .get();
        // The flag marks the label itself: its text and identity are kept.
        expect(rows.single.data, {'label': 'rent', 'spendable': 0});
      } finally {
        await current.handle.close();
      }
    },
  );
  test('a source without labels keeps its freeze above the new id', () async {
    legacy(
      empty: true,
      sequence: null,
      extend: (db) {
        db.execute(
          "INSERT INTO frozen_utxos VALUES ('$mainnet','frozen-tx',2)",
        );
      },
    );
    expect(await owner.importLegacy(source()), isA<Ok>());
    final current = await store();
    try {
      final rows = await current.database
          .customSelect('SELECT id, label, reference, spendable FROM labels')
          .get();
      expect(rows.single.data, {
        'id': 1,
        'label': '',
        'reference': 'frozen-tx:2',
        'spendable': 0,
      });
      // The freeze allocated an id the source never had: the high-water mark
      // must cover it, or the next label would reuse id 1.
      expect(await readLabelsSequence(current.database), 1);
      await current.database.customStatement(
        "INSERT INTO labels (label, reference, type) VALUES ('next','ref','tx')",
      );
      final next = await current.database
          .customSelect('SELECT MAX(id) AS id FROM labels')
          .getSingle();
      expect(next.read<int>('id'), 2);
    } finally {
      await current.handle.close();
    }
  });
  test('a source sequence above the imported rows is kept', () async {
    legacy(
      empty: true,
      sequence: 5,
      extend: (db) {
        db.execute(
          "INSERT INTO frozen_utxos VALUES ('$mainnet','frozen-tx',2)",
        );
      },
    );
    expect(await owner.importLegacy(source()), isA<Ok>());
    final current = await store();
    try {
      expect(await readLabelsSequence(current.database), 5);
    } finally {
      await current.handle.close();
    }
  });
  test('valid receipt plus unknown receipt never permits replay', () async {
    legacy();
    expect(await owner.importLegacy(source()), isA<Ok>());
    final current = await store();
    await current.database.customStatement(
      "INSERT INTO legacy_import_receipts VALUES ('unknown')",
    );
    expect(await owner.receipt(), isA<Err>());
    expect(await owner.importLegacy(source()), isA<Err>());
    await current.handle.close();
  });

  test('owner replay preserves live freeze changes without source', () async {
    legacy();
    expect(await owner.importLegacy(source()), isA<Ok>());
    final current = await store();
    await current.database.customStatement(
      "INSERT INTO labels(label, reference, type, origin, spendable) "
      "VALUES ('', 'live-tx:3', 'output', 'live', 0)",
    );
    await source().file.delete();
    expect(await owner.importLegacy(source()), isA<Ok>());
    expect(
      await current.database
          .customSelect('SELECT * FROM labels WHERE spendable = 0')
          .get(),
      hasLength(3),
    );
    await current.handle.close();
  });

  test(
    'Payjoin, reservations and the freeze port share the owner store',
    () async {
      expect(await owner.initializeFresh(), isA<Ok>());
      final current = await store();
      final services = GetIt.asNewInstance();
      addTearDown(services.reset);
      final labels = createLabelsForTesting(
        database: current.database,
        listAttributedFreezes: () => fail('Unexpected freeze read'),
        freezeAttributedOutpoints: (_) => fail('Unexpected freeze'),
        openWallet: (_) async => throw StateError('Wallet must remain lazy'),
      );
      setupLabels(services, labels);
      final key = WalletKey(
        id: 'different-wallet',
        network: BitcoinNetwork.mainnet,
      );
      expect(
        await labels.store(
          NewLabel.addr(
            address: 'global-reference',
            label: LabelSystem.payjoin.label,
            origin: 'origin',
          ),
        ),
        isA<Ok>(),
      );
      expect(
        await services<ReservedAddressPort>().isReserved(
          key,
          'global-reference',
        ),
        isA<Ok<bool, SyncFailure>>().having(
          (result) => result.value,
          'reserved',
          isTrue,
        ),
      );
      final txid = 'a' * 64;
      await services<PayjoinLabelsPort>().labelTransaction(
        walletId: 'origin',
        transactionId: txid,
      );
      final fetched = await labels.fetch(reference: txid);
      expect(
        (fetched as Ok<List<Label>, LabelFailure>).value.single.origin,
        'origin',
      );
      expect(services<FreezeStorePort>(), same(labels.freezes));
      await current.handle.close();
    },
  );

  test(
    'unavailable freeze storage returns error instead of empty set',
    () async {
      legacy();
      expect(await owner.importLegacy(source()), isA<Ok>());
      final current = await store();
      final freezes = LabelsFreezeStore(database: current.database);
      await current.database.customStatement('DROP TABLE labels');
      expect(
        await freezes.readAll(),
        isA<Err<List<FrozenOutpoint>, SyncFailure>>(),
      );
      await current.handle.close();
    },
  );

  test('wrong key and sidecar-only state cannot reopen the owner', () async {
    expect(await owner.initializeFresh(), isA<Ok>());
    expect(await owner.close(), isA<Ok>());
    await admission.close();
    final before = await destination().readAsBytes();
    FakeSecureStoragePlatform().install();
    expect(await keys.getOrCreate(name: 'main'), isA<Ok>());
    final shared = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    addTearDown(shared.close);
    expect(await participant().inspect(shared), isA<Err>());
    expect(await destination().readAsBytes(), before);

    await destination().rename('${destination().path}.retained');
    final sidecar = await File('${destination().path}-wal').create();
    expect(await participant().inspect(shared), isA<Err>());
    expect(sidecar.existsSync(), isTrue);
    expect(destination().existsSync(), isFalse);
    await shared.close();
  });

  test('failure before fresh commit does not claim readiness', () async {
    checkpoint = (step) async {
      if (step == 'fresh-receipt') {
        throw const FileSystemException('injected checkpoint');
      }
    };
    expect(await owner.initializeFresh(), isA<Err>());
    expect(
      await owner.receipt(),
      isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
        (r) => r.value,
        'readiness',
        OwnerReadiness.pending,
      ),
    );
    checkpoint = null;
    expect(await owner.initializeFresh(), isA<Ok>());
  });
}
