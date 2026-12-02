import 'dart:io';

import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/migration.dart';
import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/db/drift_swap_row_store.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _LegacyRoot appDb;
  late BoltzSwapsDatabase swapsDb;
  late DriftSwapRowStore rows;
  late Directory directory;
  late File root;
  late BoltzCutover migration;
  late NativeFileGate gate;

  Future<void> run() async {
    final admission = await gate.acquire(
      exclusive: true,
      timeout: const Duration(seconds: 2),
    ) as ExclusiveAdmission;
    try {
      final owner = await migration.participant.prepare(
        admission,
        OwnerOrigin.legacy,
      );
      expect(owner, isA<Ok>());
      final prepared = (owner as Ok<PreparedOwner, LegacyImportFailure>).value;
      expect(
        await prepared.importLegacy(LegacySource(root, _LegacyRoot.version)),
        isA<Ok>(),
      );
      expect(await prepared.close(), isA<Ok>());
    } finally {
      await admission.close();
    }
  }

  /// The published root's own columns, written as raw SQL: the owner schema
  /// this test file also imports no longer has `is_testnet` or `network`.
  Future<void> insertRow(
    String id, {
    required SwapRowDirection direction,
    String status = 'pending',
    String? paymentAddress = 'lockup-address',
    String? refundTxid,
    String type = 'bitcoinToLiquid',
    int isTestnet = 0,
  }) => appDb.customStatement(
    'INSERT INTO swaps (id, type, direction, status, is_testnet, key_index, '
    'creation_time, send_wallet_id, payment_address, payment_amount, invoice, '
    'refund_txid) VALUES (?, ?, ?, ?, ?, 0, 1, ?, ?, 1000, ?, ?)',
    [
      id,
      type,
      direction.name,
      status,
      isTestnet,
      'wallet-1',
      paymentAddress,
      'lnbc1',
      refundTxid,
    ],
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('boltz-owner-');
    root = File('${directory.path}/root.sqlite');
    final file = File('${directory.path}/swaps.sqlite');
    appDb = _LegacyRoot(NativeDatabase(root));
    swapsDb = BoltzSwapsDatabase(NativeDatabase(file));
    rows = DriftSwapRowStore(swapsDb);
    gate = NativeFileGate(File('${directory.path}/lifecycle.lock'));
    migration = BoltzCutover(
      file: file,
      standalone: File('${directory.path}/boltz_swaps.sqlite'),
      executor: (_) => _executor(file.path),
    );
  });

  tearDown(() async {
    await appDb.close();
    await swapsDb.close();
    await directory.delete(recursive: true);
  });

  test('preserves incomplete rows without claiming they are usable', () async {
    await insertRow('chainSwap001', direction: SwapRowDirection.onchain);
    await insertRow(
      'brokenSend01',
      direction: SwapRowDirection.send,
      paymentAddress: null,
    );

    await run();

    expect(await rows.fetch(BitcoinNetwork.mainnet, 'chainSwap001'), isNotNull);
    final incomplete = await (swapsDb.select(
      swapsDb.swaps,
    )..where((table) => table.id.equals('brokenSend01'))).getSingle();
    expect(incomplete.paymentAddress, isNull);
    expect(
      await hasLegacyImportReceipt(swapsDb, 'split-v1/swaps'),
      isA<Ok<bool, LegacyImportFailure>>().having(
        (r) => r.value,
        'receipt',
        true,
      ),
    );
  });

  test('carries the refunded backfill across', () async {
    await insertRow(
      'refunded0001',
      direction: SwapRowDirection.onchain,
      status: 'completed',
      refundTxid: 'refund-txid',
    );

    await run();

    expect(
      (await rows.fetch(BitcoinNetwork.mainnet, 'refunded0001'))?.status,
      'refunded',
    );
  });

  test('reopens a raw refundable swap skipped by the old import', () async {
    await insertRow(
      'refund000001',
      direction: SwapRowDirection.send,
      status: 'expired',
      paymentAddress: null,
    );
    await appDb.customStatement(
      "UPDATE swaps SET refund_address = 'refund-destination', "
      "send_txid = 'lockup-id' WHERE id = 'refund000001'",
    );
    await insertRow(
      'refund000002',
      direction: SwapRowDirection.send,
      status: 'refundable',
    );
    final source = await appDb
        .customSelect('SELECT * FROM swaps ORDER BY id')
        .get();
    // A v2 standalone source: the published column set (which still carries
    // `is_testnet`), the lockup/provider additions, and its import marker.
    final old = sqlite.sqlite3.open(migration.standalone.path);
    try {
      old.execute('''
        CREATE TABLE swaps (
          id TEXT NOT NULL PRIMARY KEY, type TEXT NOT NULL,
          direction TEXT NOT NULL, status TEXT NOT NULL,
          is_testnet INTEGER NOT NULL, key_index INTEGER NOT NULL,
          creation_time INTEGER NOT NULL, completion_time INTEGER,
          receive_wallet_id TEXT, send_wallet_id TEXT, invoice TEXT,
          payment_address TEXT, payment_amount INTEGER, receive_address TEXT,
          receive_txid TEXT, send_txid TEXT, preimage TEXT,
          refund_address TEXT, refund_txid TEXT, boltz_fees INTEGER,
          lockup_fees INTEGER, claim_fees INTEGER, refund_fees INTEGER,
          server_network_fees INTEGER,
          was_direct_payment INTEGER NOT NULL DEFAULT 0,
          recovered INTEGER NOT NULL DEFAULT 0,
          pending_lockup_tx TEXT, pending_lockup_txid TEXT, provider TEXT
        )
      ''');
      old.execute(
        'CREATE TABLE swap_data_migrations ('
        'name TEXT NOT NULL PRIMARY KEY, completed_at INTEGER NOT NULL)',
      );
      old.execute(
        "INSERT INTO swap_data_migrations (name,completed_at) "
        "VALUES ('app-db-swaps-v1',1700000000)",
      );
      final columns = [
        'id',
        'type',
        'direction',
        'status',
        'is_testnet',
        'key_index',
        'creation_time',
        'completion_time',
        'receive_wallet_id',
        'send_wallet_id',
        'invoice',
        'payment_address',
        'payment_amount',
        'receive_address',
        'receive_txid',
        'send_txid',
        'preimage',
        'refund_address',
        'refund_txid',
        'boltz_fees',
        'lockup_fees',
        'claim_fees',
        'refund_fees',
        'server_network_fees',
        'was_direct_payment',
        'recovered',
      ];
      final statement = old.prepare(
        'INSERT INTO swaps (${columns.join(',')},provider) '
        'VALUES (${List.filled(columns.length, '?').join(',')},?)',
      );
      try {
        for (final row in source) {
          statement.execute([
            for (final column in columns) row.data[column],
            'boltz',
          ]);
        }
      } finally {
        statement.close();
      }
      old.execute('PRAGMA user_version = 2');
    } finally {
      old.close();
    }

    await run();

    final admission = await gate.acquire(
      exclusive: false,
      timeout: const Duration(seconds: 2),
    ) as RuntimeAdmission;
    try {
      final opened = await migration.open(admission);
      await opened.fold((store) async {
        final imported = await store.database
            .customSelect('SELECT * FROM swaps ORDER BY id')
            .get();
        expect(imported, hasLength(source.length));
        expect(
          imported.first.data,
          containsPair('refund_address', 'refund-destination'),
        );
        expect(imported.first.data, containsPair('refund_txid', null));
        expect(imported.last.data, containsPair('status', 'refundable'));
        expect(
          [
            for (final row in imported)
              Map.fromEntries(
                row.data.entries.where(
                  (entry) => source.first.data.containsKey(entry.key),
                ),
              ),
          ],
          // The legacy 0/1 flag is replaced by the qualified network.
          [
            for (final row in source)
              Map.fromEntries(
                row.data.entries.where((entry) => entry.key != 'is_testnet'),
              ),
          ],
        );
      }, (_) async => fail('Could not reopen Boltz destination'));
    } finally {
      await admission.close();
    }
  });

  test('runs once and never overwrites what the engine wrote', () async {
    await insertRow('chainSwap001', direction: SwapRowDirection.onchain);
    await run();
    final imported = await rows.fetch(BitcoinNetwork.mainnet, 'chainSwap001');
    if (imported == null) fail('chain swap was not imported');
    await rows.store(imported.copyWith(status: 'paid'));
    await insertRow('lateRow00001', direction: SwapRowDirection.onchain);

    await run();

    expect(
      (await rows.fetch(BitcoinNetwork.mainnet, 'chainSwap001'))?.status,
      'paid',
    );
    expect(await rows.fetch(BitcoinNetwork.mainnet, 'lateRow00001'), isNull);
  });

  test('finished swaps of every kind keep their history', () async {
    await appDb.customStatement(
      'INSERT INTO swaps (id, type, direction, status, is_testnet, key_index, '
      'creation_time, completion_time, receive_wallet_id, receive_address, '
      'receive_txid, invoice, boltz_fees, lockup_fees, claim_fees) '
      'VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'receiveDone1',
        'lightningToBitcoin',
        SwapRowDirection.receive.name,
        'completed',
        3,
        100,
        200,
        'wallet-btc',
        'bc1-receive',
        'receive-txid',
        'lnbc-receive',
        25,
        150,
        140,
      ],
    );
    await appDb.customStatement(
      'INSERT INTO swaps (id, type, direction, status, is_testnet, key_index, '
      'creation_time, completion_time, send_wallet_id, payment_address, '
      'payment_amount, invoice, send_txid, preimage, boltz_fees, lockup_fees) '
      'VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'sendDone0001',
        'liquidToLightning',
        SwapRowDirection.send.name,
        'completed',
        4,
        300,
        400,
        'wallet-lbtc',
        'lq-lockup',
        5000,
        'lnbc-send',
        'send-txid',
        'send-preimage',
        5,
        30,
      ],
    );
    await appDb.customStatement(
      'INSERT INTO swaps (id, type, direction, status, is_testnet, key_index, '
      'creation_time, completion_time, send_wallet_id, receive_wallet_id, '
      'payment_address, payment_amount, receive_address, send_txid, '
      'receive_txid, boltz_fees, lockup_fees, claim_fees, server_network_fees) '
      'VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'chainDone001',
        'liquidToBitcoin',
        SwapRowDirection.onchain.name,
        'completed',
        5,
        500,
        600,
        'wallet-lbtc',
        'wallet-btc',
        'lq-chain-lockup',
        60000,
        'bc1-chain-receive',
        'chain-send-txid',
        'chain-receive-txid',
        60,
        40,
        200,
        300,
      ],
    );

    await run();

    final receive = (await rows.fetch(
      BitcoinNetwork.mainnet,
      'receiveDone1',
    ))?.toJson();
    expect(receive, containsPair('status', 'completed'));
    expect(receive, containsPair('keyIndex', 3));
    expect(receive, containsPair('completionTime', 200));
    expect(receive, containsPair('receiveTxid', 'receive-txid'));
    expect(receive, containsPair('invoice', 'lnbc-receive'));
    expect(receive, containsPair('claimFees', 140));

    final send = (await rows.fetch(
      LiquidNetwork.mainnet,
      'sendDone0001',
    ))?.toJson();
    expect(send, containsPair('status', 'completed'));
    expect(send, containsPair('paymentAmount', 5000));
    expect(send, containsPair('sendTxid', 'send-txid'));
    expect(send, containsPair('preimage', 'send-preimage'));
    expect(send, containsPair('completionTime', 400));

    final chain = (await rows.fetch(
      LiquidNetwork.mainnet,
      'chainDone001',
    ))?.toJson();
    expect(chain, containsPair('status', 'completed'));
    expect(chain, containsPair('receiveWalletId', 'wallet-btc'));
    expect(chain, containsPair('sendTxid', 'chain-send-txid'));
    expect(chain, containsPair('receiveTxid', 'chain-receive-txid'));
    expect(chain, containsPair('serverNetworkFees', 300));
    expect(chain, containsPair('completionTime', 600));
  });
}

/// Only the two tables the cutover reads, with the v16 root's raw columns.
final class _LegacyRoot extends BoltzSwapsDatabase {
  static const version = 16;

  _LegacyRoot(super.executor);

  @override
  int get schemaVersion => version;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await customStatement('''
        CREATE TABLE swaps (
          id TEXT NOT NULL PRIMARY KEY, type TEXT NOT NULL,
          direction TEXT NOT NULL, status TEXT NOT NULL,
          is_testnet INTEGER NOT NULL CHECK (is_testnet IN (0, 1)),
          key_index INTEGER NOT NULL, creation_time INTEGER NOT NULL,
          completion_time INTEGER, receive_wallet_id TEXT, send_wallet_id TEXT,
          invoice TEXT, payment_address TEXT, payment_amount INTEGER,
          receive_address TEXT, receive_txid TEXT, send_txid TEXT,
          preimage TEXT, refund_address TEXT, refund_txid TEXT,
          boltz_fees INTEGER, lockup_fees INTEGER, claim_fees INTEGER,
          refund_fees INTEGER, server_network_fees INTEGER,
          was_direct_payment INTEGER NOT NULL DEFAULT 0 CHECK (was_direct_payment IN (0, 1)),
          recovered INTEGER NOT NULL DEFAULT 0 CHECK (recovered IN (0, 1))
        )
      ''');
      await migrator.createTable(autoSwap);
    },
  );
}

Future<Result<QueryExecutor, LegacyImportFailure>> Function() _executor(
  String path,
) =>
    () async => Ok(NativeDatabase(File(path)));
