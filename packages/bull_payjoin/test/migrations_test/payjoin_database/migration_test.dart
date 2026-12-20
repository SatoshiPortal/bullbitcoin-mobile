// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException, sqlite3;
import 'package:bull_payjoin/src/data/payjoin_database.dart';
import 'package:test/test.dart';

import '../../../../../tools/testing/sqlite_test_timing.dart';
import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('simple database migrations', () {
    // These simple tests verify all possible schema updates with a simple (no
    // data) migration. This is a quick way to ensure that written database
    // migrations properly alter the schema.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = PayjoinDatabase.forTesting(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  // Schema 1 shipped with one switch that gated both sending and receiving
  // between users. After the upgrade both of those keep its value, the
  // exchange switches start on, and existing receivers stay user receivers.
  for (final enabled in [1, 0]) {
    test('migration from v1 to v2 keeps enabled=$enabled for send and '
        'receive', () async {
      final oldPayjoinPoliciesData = <v1.PayjoinPoliciesData>[
        v1.PayjoinPoliciesData(
          id: 1,
          enabled: enabled,
          minimumAmountSat: 12345,
          sessionLifetimeSeconds: 3600,
        ),
      ];
      final expectedNewPayjoinPoliciesData = <v2.PayjoinPoliciesData>[
        v2.PayjoinPoliciesData(
          id: 1,
          enabled: enabled,
          sendEnabled: enabled,
          buyEnabled: 1,
          sellEnabled: 1,
          minimumAmountSat: 12345,
          sessionLifetimeSeconds: 3600,
        ),
      ];

      final oldPayjoinReceiversData = <v1.PayjoinReceiversData>[
        const v1.PayjoinReceiversData(
          id: 'receiver-1',
          address: 'bc1qexample',
          isTestnet: 0,
          receiver: '[]',
          walletId: 'wallet-1',
          pjUri: 'bitcoin:bc1qexample?pj=https://payjo.in/abc',
          maxFeeRateSatPerVb: 20,
          createdAt: 1700000000,
          expireAfterSec: 86400,
          isExpired: 0,
          isCompleted: 0,
          isAborted: 0,
        ),
      ];
      final expectedNewPayjoinReceiversData = <v2.PayjoinReceiversData>[
        const v2.PayjoinReceiversData(
          id: 'receiver-1',
          address: 'bc1qexample',
          isTestnet: 0,
          receiver: '[]',
          walletId: 'wallet-1',
          pjUri: 'bitcoin:bc1qexample?pj=https://payjo.in/abc',
          maxFeeRateSatPerVb: 20,
          createdAt: 1700000000,
          expireAfterSec: 86400,
          isExpired: 0,
          isCompleted: 0,
          isAborted: 0,
          isTrade: 0,
        ),
      ];

      final oldPayjoinSendersData = <v1.PayjoinSendersData>[];
      final expectedNewPayjoinSendersData = <v2.PayjoinSendersData>[];

      final oldPayjoinMigrationsData = <v1.PayjoinMigrationsData>[];
      final expectedNewPayjoinMigrationsData = <v2.PayjoinMigrationsData>[];

      await verifier.testWithDataIntegrity(
        oldVersion: 1,
        newVersion: 2,
        createOld: v1.DatabaseAtV1.new,
        createNew: v2.DatabaseAtV2.new,
        openTestedDatabase: PayjoinDatabase.forTesting,
        createItems: (batch, oldDb) {
          batch.insertAll(oldDb.payjoinSenders, oldPayjoinSendersData);
          batch.insertAll(oldDb.payjoinReceivers, oldPayjoinReceiversData);
          batch.insertAll(oldDb.payjoinPolicies, oldPayjoinPoliciesData);
          batch.insertAll(oldDb.payjoinMigrations, oldPayjoinMigrationsData);
        },
        validateItems: (newDb) async {
          expect(
            expectedNewPayjoinSendersData,
            await newDb.select(newDb.payjoinSenders).get(),
          );
          expect(
            expectedNewPayjoinReceiversData,
            await newDb.select(newDb.payjoinReceivers).get(),
          );
          expect(
            expectedNewPayjoinPoliciesData,
            await newDb.select(newDb.payjoinPolicies).get(),
          );
          expect(
            expectedNewPayjoinMigrationsData,
            await newDb.select(newDb.payjoinMigrations).get(),
          );
        },
      );
    });
  }

  const insertSender =
      'INSERT INTO payjoin_senders '
      '(uri, is_testnet, sender, wallet_id, original_psbt, original_tx_id, '
      'amount_sat, created_at, expire_after_sec, proposal_psbt, tx_id, '
      'is_expired, is_completed, is_aborted) '
      "VALUES (?, 0, '[]', 'wallet-1', 'cHNidP8=', 'original-tx', 50000, "
      '1700000000, 86400, ?, ?, ?, ?, ?)';

  Future<void> seedSenders(v2.DatabaseAtV2 old) async {
    for (final (uri, proposal, expired, completed, aborted) in [
      ('unfinished-with-proposal', 'cHNidP8=', 0, 0, 0),
      ('unfinished-without-proposal', null, 0, 0, 0),
      ('expired', 'cHNidP8=', 1, 0, 0),
      ('completed', 'cHNidP8=', 0, 1, 0),
      ('aborted', null, 0, 0, 1),
    ]) {
      await old.customStatement(insertSender, [
        uri,
        proposal,
        if (proposal == null) null else 'payjoin-tx',
        expired,
        completed,
        aborted,
      ]);
    }
  }

  Future<Map<String, int>> evidenceByUri(PayjoinDatabase db) async => {
    for (final row in await db.select(db.payjoinSenders).get())
      row.uri: row.hasNetworkEvidence ? 1 : 0,
  };

  // Schema 2 kept no trace of a payment that went out without a recorded
  // outcome, so an unfinished sender cannot be told apart from one that never
  // attempted: it must migrate as holding evidence, never as free to release.
  test(
    'migration from v2 to v3 assumes evidence for unfinished senders',
    () async {
      final schema = await verifier.schemaAt(2);
      final old = v2.DatabaseAtV2(schema.newConnection());
      await seedSenders(old);
      await old.close();

      final db = PayjoinDatabase.forTesting(schema.newConnection());
      await verifier.migrateAndValidate(db, 3);

      expect(await evidenceByUri(db), {
        'unfinished-with-proposal': 1,
        'unfinished-without-proposal': 1,
        'expired': 0,
        'completed': 0,
        'aborted': 0,
      });
      final kept =
          await (db.select(db.payjoinSenders)
                ..where((row) => row.uri.equals('unfinished-with-proposal')))
              .getSingle();
      expect(kept.proposalPsbt, 'cHNidP8=');
      expect(kept.txId, 'payjoin-tx');
      expect(kept.originalTxId, 'original-tx');
      await db.close();
    },
  );

  test('re-running the v2 to v3 step never backfills again', () async {
    final schema = await verifier.schemaAt(2);
    final old = v2.DatabaseAtV2(schema.newConnection());
    await seedSenders(old);
    await old.close();
    final first = PayjoinDatabase.forTesting(schema.newConnection());
    await verifier.migrateAndValidate(first, 3);
    // What a session created after the upgrade, or a withdrawn attempt, holds.
    await first.customStatement(
      'UPDATE payjoin_senders SET has_network_evidence = 0',
    );
    await first.customStatement('PRAGMA user_version = 2');
    await first.close();

    final second = PayjoinDatabase.forTesting(schema.newConnection());
    await verifier.migrateAndValidate(second, 3);
    expect((await evidenceByUri(second)).values, everyElement(0));
    await second.close();
  });

  test('two connections reaching the v2 to v3 step together both '
      'open', () async {
    // Relies on Melos classifying bull_payjoin under --flutter (via sync and
    // legacy_storage) so flutter_test_config.dart disables the VM profiler.
    if (Platform.environment['CI'] == 'true') {
      expect(sqliteTimingSkipReason, isNull, reason: sqliteTimingSkipReason);
    }
    final directory = await Directory.systemTemp.createTemp('payjoin-v3-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/payjoin.sqlite');
    final old = v2.DatabaseAtV2(
      NativeDatabase(
        file,
        setup: (db) => db.execute('PRAGMA journal_mode = WAL;'),
      ),
    );
    await seedSenders(old);
    await old.close();

    // Each connection runs in its own isolate, like the app's: one waiting on
    // the other's write lock cannot stall the one that has to commit.
    final barrier = _MigrationBarrier();
    PayjoinDatabase open() => PayjoinDatabase.forTesting(
      NativeDatabase.createInBackground(
        file,
        setup: (db) => db.execute('PRAGMA busy_timeout = 2000;'),
      ).interceptWith(barrier),
    );
    final first = open();
    final second = open();
    try {
      final evidence = await Future.wait([
        evidenceByUri(first),
        evidenceByUri(second),
      ]);

      // Both connections observed schema 2 before either started its migration.
      expect(barrier.arrivals, 2);
      const migrated = {
        'unfinished-with-proposal': 1,
        'unfinished-without-proposal': 1,
        'expired': 0,
        'completed': 0,
        'aborted': 0,
      };
      expect(evidence, [migrated, migrated]);
    } finally {
      await first.close();
      await second.close();
    }

    // Verify user_version directly before reopening through Drift so Drift
    // cannot repair a stale schema version behind the test's back.
    final raw = sqlite3.open(file.path);
    try {
      expect(raw.select('PRAGMA user_version').single.values.single, 3);
    } finally {
      raw.close();
    }

    final reopened = PayjoinDatabase.forTesting(NativeDatabase(file));
    addTearDown(reopened.close);
    await verifier.migrateAndValidate(reopened, 3);
    expect(await reopened.select(reopened.payjoinSenders).get(), hasLength(5));
    const migrated = {
      'unfinished-with-proposal': 1,
      'unfinished-without-proposal': 1,
      'expired': 0,
      'completed': 0,
      'aborted': 0,
    };
    expect(await evidenceByUri(reopened), migrated);
  });

  group('network identity', () {
    const insertSenderWithFlag =
        'INSERT INTO payjoin_senders '
        '(uri, is_testnet, sender, wallet_id, original_psbt, original_tx_id, '
        'amount_sat, created_at, expire_after_sec, proposal_psbt, tx_id, '
        'is_expired, is_completed, is_aborted) '
        "VALUES (?, ?, '[]', 'wallet-1', 'cHNidP8=', 'original-tx', 50000, "
        '1700000000, 86400, NULL, NULL, 0, 0, 0)';

    const insertFinalSender =
        'INSERT INTO payjoin_senders '
        '(network, uri, sender, wallet_id, original_psbt, original_tx_id, '
        'amount_sat, created_at, expire_after_sec, is_expired, '
        'is_completed, is_aborted) '
        "VALUES (?, ?, '[]', 'wallet-1', 'cHNidP8=', 'original-tx', 50000, "
        '1700000000, 86400, 0, 0, 0)';

    const insertFinalReceiver =
        'INSERT INTO payjoin_receivers '
        '(network, id, address, receiver, wallet_id, pj_uri, '
        'max_fee_rate_sat_per_vb, created_at, expire_after_sec, '
        'is_expired, is_completed, is_aborted, is_trade) '
        "VALUES (?, ?, 'address-fixture', '[]', 'wallet-1', 'bitcoin:fixture', "
        '20, 1700000000, 86400, 0, 0, 0, 0)';

    const insertReceiverWithFlag =
        'INSERT INTO payjoin_receivers '
        '(id, address, is_testnet, receiver, wallet_id, pj_uri, '
        'max_fee_rate_sat_per_vb, created_at, expire_after_sec, '
        'is_expired, is_completed, is_aborted) '
        "VALUES (?, 'address-fixture', ?, '[]', 'wallet-1', 'bitcoin:fixture', "
        '20, 1700000000, 86400, 0, 0, 0)';

    Future<File> seed(
      Directory directory, {
      required int version,
      List<(String, int)> senders = const [],
      List<(String, int)> receivers = const [],
    }) async {
      final file = File('${directory.path}/payjoin.sqlite');
      final old = version == 1
          ? v1.DatabaseAtV1(NativeDatabase(file))
          : v2.DatabaseAtV2(NativeDatabase(file));
      await old.customStatement('PRAGMA user_version = $version');
      for (final (uri, flag) in senders) {
        await old.customStatement(insertSenderWithFlag, [uri, flag]);
      }
      for (final (id, flag) in receivers) {
        await old.customStatement(insertReceiverWithFlag, [id, flag]);
      }
      await old.close();
      return file;
    }

    Future<Directory> tempDirectory() async {
      final directory = await Directory.systemTemp.createTemp('payjoin-v3-');
      addTearDown(() => directory.delete(recursive: true));
      return directory;
    }

    /// The published flag is the only identity v1 and v2 carry.
    test('v2 rows of both tables keep mainnet and testnet', () async {
      final directory = await tempDirectory();
      final file = await seed(
        directory,
        version: 2,
        senders: [('sender-main', 0), ('sender-test', 1)],
        receivers: [('receiver-main', 0), ('receiver-test', 1)],
      );
      final db = PayjoinDatabase.forTesting(NativeDatabase(file));
      try {
        expect(
          {
            for (final row in await db.select(db.payjoinSenders).get())
              row.uri: row.network,
          },
          {'sender-main': 'bitcoinMainnet', 'sender-test': 'bitcoinTestnet'},
        );
        expect(
          {
            for (final row in await db.select(db.payjoinReceivers).get())
              row.id: row.network,
          },
          {
            'receiver-main': 'bitcoinMainnet',
            'receiver-test': 'bitcoinTestnet',
          },
        );
      } finally {
        await db.close();
      }
    });

    test('v1 rows backfill their network too', () async {
      final directory = await tempDirectory();
      final file = await seed(
        directory,
        version: 1,
        senders: [('sender-test', 1)],
      );
      final db = PayjoinDatabase.forTesting(NativeDatabase(file));
      try {
        final row = await db.select(db.payjoinSenders).getSingle();
        expect(row.network, 'bitcoinTestnet');
      } finally {
        await db.close();
      }
    });

    test(
      'the final schema qualifies the identity and drops the flag',
      () async {
        final directory = await tempDirectory();
        final file = await seed(
          directory,
          version: 2,
          senders: [('sender-1', 0)],
          receivers: [('receiver-1', 1)],
        );
        final db = PayjoinDatabase.forTesting(NativeDatabase(file));
        try {
          await db.select(db.payjoinSenders).get();
          for (final (table, idColumn) in [
            ('payjoin_senders', 'uri'),
            ('payjoin_receivers', 'id'),
          ]) {
            final columns = await db
                .customSelect("PRAGMA table_info('$table')")
                .get();
            final byName = {
              for (final column in columns) column.read<String>('name'): column,
            };
            expect(byName, isNot(contains('is_testnet')));
            expect(byName['network']?.read<int>('notnull'), 1);
            expect(
              [
                for (final column in columns)
                  if (column.read<int>('pk') > 0)
                    (column.read<int>('pk'), column.read<String>('name')),
              ]..sort((a, b) => a.$1.compareTo(b.$1)),
              [(1, 'network'), (2, idColumn)],
            );
          }
          // One identity per network: the same uri or id may exist on another
          // network, never twice on the same one.
          await db.customStatement(insertFinalSender, [
            'bitcoinTestnet',
            'sender-1',
          ]);
          await expectLater(
            db.customStatement(insertFinalSender, [
              'bitcoinTestnet',
              'sender-1',
            ]),
            throwsA(isA<Exception>()),
          );
          await db.customStatement(insertFinalReceiver, [
            'bitcoinMainnet',
            'receiver-1',
          ]);
        } finally {
          await db.close();
        }
      },
    );

    // The published flag is constrained to 0/1, so no row can carry another
    // value. What a crash can leave is a final senders table beside a
    // published receivers table: that shape must never be recorded as ready.
    test(
      'a torn copy is refused instead of being recorded as migrated',
      () async {
        final directory = await tempDirectory();
        final file = await seed(
          directory,
          version: 2,
          senders: [('sender-1', 0)],
          receivers: [('receiver-1', 1)],
        );
        final published = sqlite3.open(file.path);
        final receiverDdl =
            published
                    .select(
                      "SELECT sql FROM sqlite_master WHERE name = 'payjoin_receivers'",
                    )
                    .single['sql']
                as String;
        published.close();

        final migrated = PayjoinDatabase.forTesting(NativeDatabase(file));
        await migrated.select(migrated.payjoinSenders).get();
        await migrated.close();

        final torn = sqlite3.open(file.path);
        try {
          torn.execute('DROP TABLE payjoin_receivers');
          torn.execute(receiverDdl);
          torn.execute(insertReceiverWithFlag, ['receiver-1', 1]);
          torn.execute('PRAGMA user_version = 2');
        } finally {
          torn.close();
        }

        final reopened = PayjoinDatabase.forTesting(NativeDatabase(file));
        await expectLater(
          reopened.select(reopened.payjoinReceivers).get(),
          throwsA(anything),
        );

        final raw = sqlite3.open(file.path);
        try {
          expect(raw.select('PRAGMA user_version').single.values.single, 2);
          expect(
            raw.select('SELECT network FROM payjoin_senders').single['network'],
            'bitcoinMainnet',
          );
          expect([
            for (final column in raw.select(
              'PRAGMA table_info(payjoin_receivers)',
            ))
              column['name'],
          ], contains('is_testnet'));
        } finally {
          raw.close();
        }
      },
    );

    test(
      'a final shape with an unknown network code is never trusted',
      () async {
        final directory = await tempDirectory();
        final file = await seed(
          directory,
          version: 2,
          senders: [('sender-1', 0)],
        );
        final migrated = PayjoinDatabase.forTesting(NativeDatabase(file));
        await migrated.select(migrated.payjoinSenders).get();
        await migrated.customStatement(
          "UPDATE payjoin_senders SET network = 'legacyTestnet'",
        );
        await migrated.customStatement('PRAGMA user_version = 2');
        await migrated.close();

        final reopened = PayjoinDatabase.forTesting(NativeDatabase(file));
        await expectLater(
          reopened.select(reopened.payjoinSenders).get(),
          throwsA(anything),
        );
        final raw = sqlite3.open(file.path);
        try {
          expect(raw.select('PRAGMA user_version').single.values.single, 2);
          expect(
            raw.select('SELECT network FROM payjoin_senders').single['network'],
            'legacyTestnet',
          );
        } finally {
          raw.close();
        }
      },
    );

    // The identity columns alone do not make a usable table: every business
    // column the schema reads and writes has to be there too. A sender table
    // reduced to its key beside a final receiver table used to be accepted as
    // already migrated, which recorded readiness over rows the app cannot
    // read.
    test('a sender table reduced to its key beside a final receiver table is '
        'never recorded as migrated', () async {
      final directory = await tempDirectory();
      final file = await seed(
        directory,
        version: 2,
        senders: [('sender-1', 0)],
        receivers: [('receiver-1', 1)],
      );
      // Reach the final schema, then keep only its receivers and leave a
      // look-alike senders table whose primary key is right and whose
      // columns are not.
      final migrated = PayjoinDatabase.forTesting(NativeDatabase(file));
      await migrated.select(migrated.payjoinSenders).get();
      await migrated.close();
      final partial = sqlite3.open(file.path);
      try {
        partial.execute('DROP TABLE payjoin_senders');
        partial.execute('''
            CREATE TABLE payjoin_senders (
              network TEXT NOT NULL,
              uri TEXT NOT NULL,
              PRIMARY KEY (network, uri)
            )
          ''');
        partial.execute('PRAGMA user_version = 2');
      } finally {
        partial.close();
      }

      final reopened = PayjoinDatabase.forTesting(NativeDatabase(file));
      await expectLater(
        reopened.select(reopened.payjoinSenders).get(),
        throwsA(anything),
      );

      final raw = sqlite3.open(file.path);
      try {
        expect(raw.select('PRAGMA user_version').single.values.single, 2);
        expect(
          [
            for (final column in raw.select(
              'PRAGMA table_info(payjoin_senders)',
            ))
              column['name'],
          ],
          ['network', 'uri'],
          reason: 'the unreadable shape was not rebuilt into readiness',
        );
      } finally {
        raw.close();
      }
    });

    // A published table that lost a business column is not a v2 file any
    // more. It is refused by the shape check, before the rebuild runs; a
    // half-way rebuild would fail on a missing column inside the transaction
    // instead, which reports a statement error rather than a schema this
    // build does not support.
    test('a published table missing a business column is refused before it is '
        'rebuilt', () async {
      final directory = await tempDirectory();
      final file = await seed(
        directory,
        version: 2,
        senders: [('sender-1', 0)],
        receivers: [('receiver-1', 1)],
      );
      final stripped = sqlite3.open(file.path);
      try {
        stripped.execute('ALTER TABLE payjoin_senders DROP COLUMN sender');
      } finally {
        stripped.close();
      }

      final reopened = PayjoinDatabase.forTesting(NativeDatabase(file));
      await expectLater(
        reopened.select(reopened.payjoinSenders).get(),
        throwsA(
          isA<Exception>().having(
            (error) => error is SqliteException,
            'a failed statement',
            isFalse,
          ),
        ),
      );

      final raw = sqlite3.open(file.path);
      try {
        expect(raw.select('PRAGMA user_version').single.values.single, 2);
        expect(
          raw
              .select(
                "SELECT name FROM sqlite_master WHERE type = 'table' "
                "AND name LIKE 'payjoin_senders_%'",
              )
              .isEmpty,
          isTrue,
          reason: 'no copy was started',
        );
        expect(
          [
            for (final column in raw.select(
              'PRAGMA table_info(payjoin_senders)',
            ))
              column['name'],
          ],
          isNot(contains('network')),
          reason: 'the legacy table was not transformed',
        );
      } finally {
        raw.close();
      }
    });
  });
}

/// Synchronizes after drift reads the schema, before migration takes a write lock.
final class _MigrationUser implements QueryExecutorUser {
  final QueryExecutorUser _user;
  final _MigrationBarrier _barrier;

  _MigrationUser(this._user, this._barrier);

  @override
  int get schemaVersion => _user.schemaVersion;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    if (details.versionBefore == 2 && details.versionNow == 3) {
      await _barrier.arrive();
    }
    await _user.beforeOpen(executor, details);
  }
}

/// Holds connections before migration until both have observed the old schema.
/// Fails the open instead of waiting forever when the second never arrives.
final class _MigrationBarrier extends QueryInterceptor {
  final _both = Completer<void>();
  int arrivals = 0;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_MigrationUser(user, this));

  Future<void> arrive() async {
    arrivals++;
    if (arrivals == 2) _both.complete();
    await _both.future.timeout(const Duration(seconds: 10));
  }
}
