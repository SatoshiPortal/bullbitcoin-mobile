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

/// Wallet ids classified by the shared root's `wallet_metadatas`: one admitted
/// mainnet wallet per chain, one proven non-mainnet wallet per chain, one row
/// whose evidence contradicts itself, and one id with no row at all.
const _admittedBitcoin = '[a1b2c3d4/84h/0h/0h]xpub-legacy-mainnet';
const _admittedLiquid = '[b1c2d3e4/84h/1776h/0h]elwpkh(xpub-legacy-liquid)';
const _excludedLiquid = '[c1d2e3f4/84h/1h/0h]elwpkh(tpub-legacy-liquid)';
const _excludedBitcoin = '[d1e2f3a4/84h/1h/0h]tpub-legacy-bitcoin';
const _quarantinedWallet = '[e1f2a3b4/84h/1h/0h]elwpkh(tpub-contradicted)';
const _missingWallet = 'wallet-without-a-legacy-row';

/// One source row of the partition-filtered cutover scenarios.
typedef _LegacySwap = ({
  String id,
  String type,
  SwapRowDirection direction,
  int isTestnet,
  Object? receiveWalletId,
  Object? sendWalletId,
});

/// Mainnet rows whose non-null references are admitted or absent (imported),
/// mainnet rows referencing an excluded or quarantined wallet (quarantined),
/// proven testnet rows (excluded) and an unknown type (quarantined).
const _partitionScenario = <_LegacySwap>[
  (
    id: 'mainnetAdm01',
    type: 'bitcoinToLightning',
    direction: SwapRowDirection.send,
    isTestnet: 0,
    receiveWalletId: null,
    sendWalletId: _admittedBitcoin,
  ),
  (
    id: 'mainnetAdm02',
    type: 'liquidToLightning',
    direction: SwapRowDirection.send,
    isTestnet: 0,
    receiveWalletId: null,
    sendWalletId: _admittedLiquid,
  ),
  (
    id: 'mainnetMiss1',
    type: 'lightningToBitcoin',
    direction: SwapRowDirection.receive,
    isTestnet: 0,
    receiveWalletId: _missingWallet,
    sendWalletId: null,
  ),
  (
    id: 'mainnetNull1',
    type: 'bitcoinToLightning',
    direction: SwapRowDirection.send,
    isTestnet: 0,
    receiveWalletId: null,
    sendWalletId: null,
  ),
  (
    id: 'mainnetExcl1',
    type: 'bitcoinToLiquid',
    direction: SwapRowDirection.onchain,
    isTestnet: 0,
    receiveWalletId: _excludedLiquid,
    sendWalletId: _admittedBitcoin,
  ),
  (
    id: 'mainnetQuar1',
    type: 'liquidToBitcoin',
    direction: SwapRowDirection.onchain,
    isTestnet: 0,
    receiveWalletId: _admittedBitcoin,
    sendWalletId: _quarantinedWallet,
  ),
  (
    id: 'testnetLiq01',
    type: 'liquidToBitcoin',
    direction: SwapRowDirection.onchain,
    isTestnet: 1,
    receiveWalletId: _admittedBitcoin,
    sendWalletId: _excludedLiquid,
  ),
  (
    id: 'testnetBtc01',
    type: 'bitcoinToLightning',
    direction: SwapRowDirection.send,
    isTestnet: 1,
    receiveWalletId: null,
    sendWalletId: _admittedBitcoin,
  ),
  (
    id: 'unknownType1',
    type: 'futureSwap01',
    direction: SwapRowDirection.send,
    isTestnet: 0,
    receiveWalletId: null,
    sendWalletId: _admittedBitcoin,
  ),
];

/// A marker outside the published 0/1 domain. The published root enforces the
/// domain with a CHECK constraint, so only a standalone source can carry it.
const _unknownFlagRow = (
  id: 'unknownFlag1',
  type: 'bitcoinToLightning',
  direction: SwapRowDirection.send,
  isTestnet: 2,
  receiveWalletId: null,
  sendWalletId: _admittedBitcoin,
);

/// A reference that is not a readable wallet id: no classification can match
/// it, so a proven mainnet row carrying it is quarantined.
final _blobReferenceRow = (
  id: 'mainnetBlob1',
  type: 'bitcoinToLightning',
  direction: SwapRowDirection.send,
  isTestnet: 0,
  receiveWalletId: null,
  sendWalletId: Uint8List.fromList(const [0, 1]),
);

/// Present in both sources with the same identity, so only one row is written
/// and the other must agree with it.
const _collisionRow = (
  id: 'collision001',
  type: 'bitcoinToLightning',
  direction: SwapRowDirection.send,
  isTestnet: 0,
  receiveWalletId: null,
  sendWalletId: null,
);

/// The networks an admitted row must never appear on besides its own.
const _allNetworks = <Network>[
  BitcoinNetwork.mainnet,
  BitcoinNetwork.testnet,
  LiquidNetwork.mainnet,
  LiquidNetwork.testnet,
];

void main() {
  late _LegacyRoot appDb;
  late BoltzSwapsDatabase swapsDb;
  late DriftSwapRowStore rows;
  late Directory directory;
  late File root;
  late BoltzCutover migration;
  late NativeFileGate gate;

  /// Runs the legacy import through the participant and returns its verdict.
  Future<Result<void, LegacyImportFailure>> importLegacy() async {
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
      final result = await prepared.importLegacy(
        LegacySource(root, _LegacyRoot.version),
      );
      expect(await prepared.close(), isA<Ok>());
      return result;
    } finally {
      await admission.close();
    }
  }

  Future<void> run() async => expect(await importLegacy(), isA<Ok>());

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

  /// Writes the shared root's wallet table the partition is classified from.
  Future<void> insertWallets() async {
    for (final (id, network) in [
      (_admittedBitcoin, 'bitcoinMainnet'),
      (_admittedLiquid, 'liquidMainnet'),
      (_excludedLiquid, 'liquidTestnet'),
      (_excludedBitcoin, 'bitcoinTestnet'),
      (_quarantinedWallet, 'bitcoinTestnet'),
    ]) {
      await appDb.customStatement(
        'INSERT INTO wallet_metadatas (id, network, xpub) VALUES (?, ?, ?)',
        [id, network, 'tpub-legacy'],
      );
    }
  }

  const insertSwaps =
      'INSERT INTO swaps (id,type,direction,status,is_testnet,key_index,'
      'creation_time,receive_wallet_id,send_wallet_id,invoice,'
      'payment_address,payment_amount) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)';

  Future<void> writeRootSwaps(Iterable<_LegacySwap> values) async {
    for (final value in values) {
      await appDb.customStatement(insertSwaps, [
        value.id,
        value.type,
        value.direction.name,
        'pending',
        value.isTestnet,
        1,
        1,
        value.receiveWalletId,
        value.sendWalletId,
        'lnbc1',
        'lockup-address',
        1000,
      ]);
    }
  }

  /// A standalone source at [version]: v1 predates the lockup/provider
  /// columns, v2 carries them.
  Future<void> writeStandaloneSwaps(
    Iterable<_LegacySwap> values, {
    required int version,
  }) async {
    final source = sqlite.sqlite3.open(migration.standalone.path);
    try {
      final additions = version == 2
          ? ', pending_lockup_tx TEXT, pending_lockup_txid TEXT, '
                'provider TEXT NOT NULL DEFAULT \'boltz\''
          : '';
      source.execute('''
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
          recovered INTEGER NOT NULL DEFAULT 0$additions
        )
      ''');
      source.execute(
        'CREATE TABLE swap_data_migrations ('
        'name TEXT NOT NULL PRIMARY KEY, completed_at INTEGER NOT NULL)',
      );
      source.execute(
        'INSERT INTO swap_data_migrations (name,completed_at) '
        "VALUES ('app-db-swaps-v1',1700000000)",
      );
      final insert = source.prepare(insertSwaps);
      try {
        for (final value in values) {
          insert.execute([
            value.id,
            value.type,
            value.direction.name,
            'pending',
            value.isTestnet,
            1,
            1,
            value.receiveWalletId,
            value.sendWalletId,
            'lnbc1',
            'lockup-address',
            1000,
          ]);
        }
      } finally {
        insert.close();
      }
      source.execute('PRAGMA user_version = $version');
    } finally {
      source.close();
    }
  }

  Future<List<Map<String, Object?>>> rootRows() async => [
    for (final row
        in await appDb.customSelect('SELECT * FROM swaps ORDER BY id').get())
      row.data,
  ];

  Future<List<Map<String, Object?>>> standaloneRows() async {
    final source = sqlite.sqlite3.open(
      migration.standalone.path,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      final rows = source.select('SELECT * FROM swaps ORDER BY id');
      return [
        for (final row in rows)
          {
            for (var index = 0; index < rows.columnNames.length; index++)
              rows.columnNames[index]: row.values[index],
          },
      ];
    } finally {
      source.close();
    }
  }

  /// Every admitted row is reachable and every rejected row is not, through
  /// the store's own identity and resume queries.
  Future<void> expectProjected({
    required Map<String, String> admitted,
    required Set<String> rejected,
  }) async {
    final stored = await swapsDb.select(swapsDb.swaps).get();
    expect(stored, hasLength(admitted.length));
    for (final entry in admitted.entries) {
      expect(
        stored.where((row) => row.id == entry.key).map((row) => row.network),
        [entry.value],
      );
      expect(await rows.fetchNetworkCodes(entry.key), {entry.value});
    }
    for (final row in stored) {
      expect(row.provider, 'boltz');
      expect(row.pendingLockupTx, isNull);
      // The legacy key index is copied verbatim: the secure counter only ever
      // grows, so dropping other rows cannot lower it.
      expect(row.keyIndex, 1);
    }
    for (final id in rejected) {
      for (final network in _allNetworks) {
        expect(await rows.fetch(network, id), isNull, reason: id);
      }
      expect(await rows.fetchNetworkCodes(id), isEmpty, reason: id);
    }
    final resumed = {
      for (final swap in await rows.fetchAll(networks: _allNetworks.toSet()))
        swap.id,
    };
    expect(resumed.difference(admitted.keys.toSet()), isEmpty);
    expect(resumed.intersection(rejected), isEmpty);
  }

  Future<void> runFresh() async {
    final admission = await gate.acquire(
      exclusive: true,
      timeout: const Duration(seconds: 2),
    ) as ExclusiveAdmission;
    try {
      final owner = await migration.participant.prepare(
        admission,
        OwnerOrigin.fresh,
      );
      expect(owner, isA<Ok>());
      final prepared = (owner as Ok<PreparedOwner, LegacyImportFailure>).value;
      expect(await prepared.initializeFresh(), isA<Ok>());
      expect(await prepared.close(), isA<Ok>());
    } finally {
      await admission.close();
    }
  }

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

  test('root: filters rows by the shared wallet partition', () async {
    await insertWallets();
    await writeRootSwaps([..._partitionScenario, _blobReferenceRow]);
    final before = await rootRows();

    await run();

    await expectProjected(
      admitted: {
        'mainnetAdm01': 'bitcoinMainnet',
        'mainnetAdm02': 'liquidMainnet',
        'mainnetMiss1': 'bitcoinMainnet',
        'mainnetNull1': 'bitcoinMainnet',
      },
      rejected: {
        'mainnetExcl1',
        'mainnetQuar1',
        'mainnetBlob1',
        'testnetLiq01',
        'testnetBtc01',
        'unknownType1',
      },
    );
    // A missing wallet keeps its reference; only the classification gates it.
    final missing = await (swapsDb.select(
      swapsDb.swaps,
    )..where((table) => table.id.equals('mainnetMiss1'))).getSingle();
    expect(missing.receiveWalletId, _missingWallet);
    expect(await rootRows(), before);
    expect(
      await rows.fetchAll(
        walletId: _excludedLiquid,
        networks: _allNetworks.toSet(),
      ),
      isEmpty,
    );
  });

  for (final version in [1, 2]) {
    test(
      'standalone v$version: filters rows by the shared wallet partition',
      () async {
        await insertWallets();
        await writeStandaloneSwaps([
          ..._partitionScenario,
          _unknownFlagRow,
          _blobReferenceRow,
        ], version: version);
        final before = await standaloneRows();

        await run();

        await expectProjected(
          admitted: {
            'mainnetAdm01': 'bitcoinMainnet',
            'mainnetAdm02': 'liquidMainnet',
            'mainnetMiss1': 'bitcoinMainnet',
            'mainnetNull1': 'bitcoinMainnet',
          },
          rejected: {
            'mainnetExcl1',
            'mainnetQuar1',
            'mainnetBlob1',
            'testnetLiq01',
            'testnetBtc01',
            'unknownType1',
            'unknownFlag1',
          },
        );
        expect(await standaloneRows(), before);
        expect(
          await rows.fetchAll(
            walletId: _excludedLiquid,
            networks: _allNetworks.toSet(),
          ),
          isEmpty,
        );
      },
    );
  }

  test('rootless: keeps references and filters on chain evidence only', () async {
    await writeStandaloneSwaps([
      ..._partitionScenario,
      _unknownFlagRow,
    ], version: 2);
    final before = await standaloneRows();

    await runFresh();

    await expectProjected(
      admitted: {
        'mainnetAdm01': 'bitcoinMainnet',
        'mainnetAdm02': 'liquidMainnet',
        'mainnetMiss1': 'bitcoinMainnet',
        'mainnetNull1': 'bitcoinMainnet',
        // Without a wallet table nothing proves these references belong to
        // another network, so the published absent-wallet behaviour keeps them.
        'mainnetExcl1': 'bitcoinMainnet',
        'mainnetQuar1': 'liquidMainnet',
      },
      rejected: {
        'testnetLiq01',
        'testnetBtc01',
        'unknownType1',
        'unknownFlag1',
      },
    );
    final kept = {
      for (final row in await swapsDb.select(swapsDb.swaps).get())
        row.id: row.network,
    };
    final excluded = await (swapsDb.select(
      swapsDb.swaps,
    )..where((table) => table.id.equals('mainnetExcl1'))).getSingle();
    expect(excluded.receiveWalletId, _excludedLiquid);
    final quarantined = await (swapsDb.select(
      swapsDb.swaps,
    )..where((table) => table.id.equals('mainnetQuar1'))).getSingle();
    expect(quarantined.sendWalletId, _quarantinedWallet);
    expect(kept.keys, isNot(contains('testnetLiq01')));
    // The fresh defaults are unchanged: both network rows, no recipient.
    final seeded = await swapsDb.select(swapsDb.autoSwap).get();
    expect(seeded.map((row) => row.network), [
      'liquidMainnet',
      'liquidTestnet',
    ]);
    expect(seeded.every((row) => row.recipientWalletId == null), isTrue);
    expect(await standaloneRows(), before);
  });

  test('a row present in both sources keeps the standalone state', () async {
    await writeStandaloneSwaps([_collisionRow], version: 2);
    await writeRootSwaps([_collisionRow]);
    // Same identity, different later state: the standalone projection is
    // written first and the root's matching identity must not overwrite it.
    await appDb.customStatement(
      "UPDATE swaps SET status = 'refunded' WHERE id = 'collision001'",
    );
    final rootBefore = await rootRows();
    final standaloneBefore = await standaloneRows();

    await run();

    final stored = await (swapsDb.select(
      swapsDb.swaps,
    )..where((table) => table.id.equals('collision001'))).getSingle();
    expect(stored.status, 'pending');
    expect(stored.network, 'bitcoinMainnet');
    expect(await rootRows(), rootBefore);
    expect(await standaloneRows(), standaloneBefore);
  });

  test('a conflicting identity across the sources fails the import', () async {
    await writeStandaloneSwaps([_collisionRow], version: 2);
    await writeRootSwaps([_collisionRow]);
    // The same swap id on the same network with a different key index is not
    // identity-consistent, so nothing is written and the receipt is not claimed.
    await appDb.customStatement(
      "UPDATE swaps SET key_index = 9 WHERE id = 'collision001'",
    );
    final rootBefore = await rootRows();
    final standaloneBefore = await standaloneRows();

    expect(await importLegacy(), isA<Err>());

    expect(await swapsDb.select(swapsDb.swaps).get(), isEmpty);
    expect(
      await hasLegacyImportReceipt(swapsDb, 'split-v1/swaps'),
      isA<Ok<bool, LegacyImportFailure>>().having(
        (r) => r.value,
        'receipt',
        false,
      ),
    );
    expect(await rootRows(), rootBefore);
    expect(await standaloneRows(), standaloneBefore);
  });

  /// One auto-swap row, with every column set so a later comparison covers all
  /// of them.
  Future<void> insertAutoSwap({
    required int id,
    required String network,
    required bool enabled,
    required String? recipient,
    required int base,
  }) => appDb
      .into(appDb.autoSwap)
      .insert(
        AutoSwapCompanion.insert(
          id: Value(id),
          network: network,
          enabled: Value(enabled),
          balanceThresholdSats: base,
          triggerBalanceSats: base + 1,
          feeThresholdPercent: base / 10,
          blockTillNextExecution: const Value(true),
          alwaysBlock: const Value(true),
          recipientWalletId: Value(recipient),
          showWarning: const Value(false),
        ),
      );

  test('clears auto-swap recipients the partition does not admit', () async {
    await insertWallets();
    await insertAutoSwap(
      id: 1,
      network: 'liquidMainnet',
      enabled: true,
      recipient: _excludedLiquid,
      base: 100,
    );
    await insertAutoSwap(
      id: 2,
      network: 'liquidTestnet',
      enabled: false,
      recipient: _missingWallet,
      base: 200,
    );
    final before = await autoSwapRows(appDb);

    await run();

    final after = await autoSwapRows(swapsDb);
    expect(after, hasLength(before.length));
    for (var index = 0; index < after.length; index++) {
      // Only `enabled` and `recipient_wallet_id` may differ, including for a
      // row whose enabled flag was already 0.
      expect(after[index], {
        ...before[index],
        'enabled': 0,
        'recipient_wallet_id': null,
      });
    }
    expect(await autoSwapRows(appDb), before);
  });

  test('keeps an admitted or empty auto-swap recipient verbatim', () async {
    await insertWallets();
    await insertAutoSwap(
      id: 1,
      network: 'liquidMainnet',
      enabled: true,
      recipient: _admittedLiquid,
      base: 100,
    );
    await insertAutoSwap(
      id: 2,
      network: 'liquidTestnet',
      enabled: true,
      recipient: null,
      base: 200,
    );
    final before = await autoSwapRows(appDb);

    await run();

    expect(await autoSwapRows(swapsDb), before);
    expect(await autoSwapRows(appDb), before);
  });
}

/// Only the tables the cutover reads, with the v16 root's raw columns.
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
      // The shared wallet table the split-v1 partition is classified from.
      await customStatement('''
        CREATE TABLE wallet_metadatas (
          id TEXT NOT NULL PRIMARY KEY, network TEXT NOT NULL,
          xpub TEXT NOT NULL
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

Future<List<Map<String, Object?>>> autoSwapRows(GeneratedDatabase db) async => [
  for (final row
      in await db.customSelect('SELECT * FROM auto_swap ORDER BY id').get())
    row.data,
];
