import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/owner_database.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:swaps/src/orders/data/order_swaps_database.dart';
import 'package:swaps/src/orders/data/order_swaps_store.dart';

void main() {
  // Each destination in this file owns a separate in-memory executor.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test(
    'the order owner keeps all request, wallet and transaction indices',
    () async {
      final database = OrderSwapsDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      const indices = <String, (List<String>, bool)>{
        'order_swaps_request_id': (['network', 'request_id'], true),
        'order_swaps_order_id': (['network', 'order_id'], true),
        'order_swaps_local_status': (['local_status'], false),
        'order_swaps_source_wallet': (['source_wallet_id'], false),
        'order_swaps_destination_wallet': (['destination_wallet_id'], false),
        'order_swaps_bitcoin_txid': (['bitcoin_transaction_id'], false),
        'order_swaps_liquid_txid': (['liquid_transaction_id'], false),
        'order_swaps_local_payin_txid': (['local_payin_transaction_id'], false),
      };
      final definitions = await database
          .customSelect(
            "SELECT name, \"unique\" FROM pragma_index_list('order_swaps') "
            "WHERE origin = 'c'",
          )
          .get();
      expect(
        definitions.map((r) => r.read<String>('name')),
        unorderedEquals(indices.keys),
      );
      for (final definition in definitions) {
        final name = definition.read<String>('name');
        final metadata = indices[name];
        if (metadata == null) fail('Unexpected index definition');
        final (columns, unique) = metadata;
        final indexed = await database
            .customSelect("PRAGMA index_info('$name')")
            .get();
        expect(
          indexed.map((row) => row.read<String>('name')).toList(),
          columns,
        );
        expect(definition.read<int>('unique'), unique ? 1 : 0);
      }
    },
  );

  test('the legacy import copies proven mainnet orders verbatim and '
      'quarantines the rest', () async {
    final destination = OrderSwapsDatabase(NativeDatabase.memory());
    addTearDown(destination.close);
    final directory = Directory.systemTemp.createTempSync('order_swaps_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/bullbitcoin_sqlite.sqlite');

    final source = sqlite3.open(file.path);
    try {
      await _createLegacyTables(destination, source);
      source.execute('BEGIN');
      for (final (id, network) in [
        (_btcMainnetWallet, 'bitcoinMainnet'),
        (_liquidMainnetWallet, 'liquidMainnet'),
        (_btcTestnetWallet, 'bitcoinTestnet'),
        (_liquidTestnetWallet, 'liquidTestnet'),
        (_unprovenWallet, 'bitcoinMainnet'),
      ]) {
        source.execute('INSERT INTO wallet_metadatas VALUES (?, ?, ?)', [
          id,
          network,
          'xpub-fixture',
        ]);
      }
      // Admitted mainnet references, plus the signed continuation fields.
      _insertOrder(
        source,
        'order-mainnet-btc',
        'mainnet',
        'bitcoin',
        'lightning',
        sourceWallet: _btcMainnetWallet,
        signedPayinTransaction: 'signed-payin-psbt',
        payinIsPsbt: 1,
      );
      _insertOrder(
        source,
        'order-mainnet-liquid',
        'mainnet',
        'liquid',
        'bitcoin',
        destinationWallet: _liquidMainnetWallet,
      );
      // A proven non-mainnet environment is excluded with its wallets.
      _insertOrder(
        source,
        'order-testnet-btc',
        'testnet',
        'bitcoin',
        'lightning',
        sourceWallet: _btcTestnetWallet,
      );
      _insertOrder(
        source,
        'order-testnet-liquid',
        'testnet',
        'lightning',
        'liquid',
        destinationWallet: _liquidTestnetWallet,
      );
      // An environment the published release never wrote.
      _insertOrder(
        source,
        'order-unknown-environment',
        'legacy-value',
        'bitcoin',
        'liquid',
      );
      // Mainnet orders whose wallet evidence is not owned.
      _insertOrder(
        source,
        'order-excluded-wallet',
        'mainnet',
        'bitcoin',
        'lightning',
        sourceWallet: _btcTestnetWallet,
      );
      _insertOrder(
        source,
        'order-quarantined-wallet',
        'mainnet',
        'bitcoin',
        'lightning',
        destinationWallet: _unprovenWallet,
      );
      _insertOrder(
        source,
        'order-unreadable-ref',
        'mainnet',
        'bitcoin',
        'lightning',
        sourceWallet: Uint8List.fromList([1, 2, 3]),
      );
      // External or deleted wallets keep their history; null names no wallet.
      _insertOrder(
        source,
        'order-external-wallet',
        'mainnet',
        'bitcoin',
        'liquid',
        sourceWallet: 'deleted-external-wallet',
        destinationWallet: 'external-exchange-wallet',
      );
      _insertOrder(source, 'order-null-refs', 'mainnet', 'liquid', 'bitcoin');
      source.execute('COMMIT');
    } finally {
      source.close();
    }

    final participant =
        OrderSwapsStore.participant(file) as ProjectedOwner<OrderSwapsDatabase>;
    final copy = participant.tables.single;
    final sourceBefore = _sourceOrders(file);
    final tablesBefore = await _destinationTables(destination);
    final copied = await readStandaloneSource(file, (source) async {
      if (source == null) fail('The standalone source must be readable');
      return copy.copyAndVerify(source, destination);
    });
    expect(copied, isTrue);

    final rows = await _destinationOrders(destination);
    expect(
      [for (final row in rows) row['local_id'] as String],
      [
        'order-external-wallet',
        'order-mainnet-btc',
        'order-mainnet-liquid',
        'order-null-refs',
      ],
    );
    expect(
      {for (final row in rows) row['local_id']: row['network']},
      {
        'order-external-wallet': 'bitcoinMainnet',
        'order-mainnet-btc': 'bitcoinMainnet',
        'order-mainnet-liquid': 'liquidMainnet',
        'order-null-refs': 'liquidMainnet',
      },
    );

    // Every selected source column is preserved, including the signed blobs,
    // resume fields, indices and receipts.
    final btc = rows.firstWhere(
      (row) => row['local_id'] == 'order-mainnet-btc',
    );
    expect(btc['source_wallet_id'], _btcMainnetWallet);
    expect(btc['destination_wallet_id'], equals(null));
    expect(btc['signed_payin_transaction'], 'signed-payin-psbt');
    expect(btc['local_payin_transaction_id'], 'local-payin-order-mainnet-btc');
    expect(btc['payin_is_psbt'], 1);
    expect(btc['order_number'], 42);
    expect(btc['created_at'], _createdAt);
    expect(btc['last_polled_at'], '2026-01-02T00:00:00.000Z');
    expect(btc['note'], 'note-order-mainnet-btc');
    expect(btc['local_status'], 'creating');
    expect(btc['purpose'], 'transfer');
    expect(btc['requested_amount_sat'], 1000);
    expect(btc['quoted_amount_sat'], 1500);

    expect(await _destinationTables(destination), tablesBefore);
    expect(_sourceOrders(file), sourceBefore);
    expect(await participant.complete?.call(null, destination), isTrue);

    // A repeat import into a fresh destination selects the same rows.
    final repeat = OrderSwapsDatabase(NativeDatabase.memory());
    addTearDown(repeat.close);
    final copiedAgain = await readStandaloneSource(file, (source) async {
      if (source == null) fail('The standalone source must be readable');
      return copy.copyAndVerify(source, repeat);
    });
    expect(copiedAgain, isTrue);
    expect(await _destinationOrders(repeat), rows);
  });

  test('unreadable wallet evidence fails verification instead of copying '
      'any order', () async {
    final destination = OrderSwapsDatabase(NativeDatabase.memory());
    addTearDown(destination.close);
    final directory = Directory.systemTemp.createTempSync('order_swaps_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/bullbitcoin_sqlite.sqlite');

    final source = sqlite3.open(file.path);
    try {
      await _createLegacyTables(destination, source);
      source.execute('INSERT INTO wallet_metadatas VALUES (?, ?, ?)', [
        Uint8List.fromList([9]),
        'bitcoinMainnet',
        'xpub-fixture',
      ]);
      _insertOrder(
        source,
        'order-mainnet-btc',
        'mainnet',
        'bitcoin',
        'lightning',
      );
    } finally {
      source.close();
    }

    final copy = (OrderSwapsStore.participant(
      file,
    ) as ProjectedOwner<OrderSwapsDatabase>).tables.single;
    final copied = await readStandaloneSource(file, (source) async {
      if (source == null) fail('The standalone source must be readable');
      return copy.copyAndVerify(source, destination);
    });
    expect(copied, isFalse);
    expect(await _destinationOrders(destination), isEmpty);
  });
}

const _createdAt = '2026-01-01T00:00:00.000Z';

/// Historical wallet rows are the shared evidence the order cutover reads.
const _walletMetadataDdl = '''
  CREATE TABLE wallet_metadatas (
    id TEXT PRIMARY KEY NOT NULL,
    network TEXT NOT NULL,
    xpub TEXT NOT NULL
  )
''';

/// One wallet of each disposition the order filter must distinguish.
const _btcMainnetWallet = 'wpkh([a1b2c3d4/84h/0h/0h])xpub6MainnetFixture/0/*';
const _liquidMainnetWallet =
    'elwpkh([a1b2c3d4/84h/1776h/0h])xpub6LiquidMainnetFixture/0/*';
const _btcTestnetWallet = 'wpkh([a1b2c3d4/84h/1h/0h])tpubTestnetFixture/0/*';
const _liquidTestnetWallet =
    'elwpkh([a1b2c3d4/84h/1h/0h])tpubLiquidTestnetFixture/0/*';
const _unprovenWallet = 'legacy-wallet-without-origin';

/// Creates the legacy order and wallet tables from the owning schema.
Future<void> _createLegacyTables(
  GeneratedDatabase destination,
  Database source,
) async {
  final ddl =
      (await destination
              .customSelect(
                "SELECT sql FROM sqlite_master WHERE name = 'order_swaps'",
              )
              .getSingle())
          .read<String>('sql');
  source.execute(ddl.replaceAll('"network"', '"environment"'));
  source.execute(_walletMetadataDdl);
}

void _insertOrder(
  Database source,
  String localId,
  String environment,
  String inNetwork,
  String outNetwork, {
  Object? sourceWallet,
  Object? destinationWallet,
  String? signedPayinTransaction,
  int? payinIsPsbt,
}) {
  source.execute(_orderInsert, [
    localId,
    'request-$localId',
    'server-$localId',
    'transfer',
    environment,
    inNetwork,
    outNetwork,
    0,
    1000,
    1500,
    sourceWallet,
    destinationWallet,
    'destination',
    'fallback',
    'completed',
    'completed',
    'completed',
    'code-$localId',
    'local-payin-$localId',
    signedPayinTransaction,
    payinIsPsbt,
    42,
    _createdAt,
    '2026-01-02T00:00:00.000Z',
    'note-$localId',
    'creating',
  ]);
}

/// The legacy order columns a selected row must preserve verbatim.
const _orderInsert = '''  INSERT INTO order_swaps (
    local_id, request_id, order_id, purpose, environment, in_network,
    out_network, is_in_amount_fixed, requested_amount_sat, quoted_amount_sat,
    source_wallet_id, destination_wallet_id, destination, fallback,
    order_status, payin_status, payout_status, message_code,
    local_payin_transaction_id, signed_payin_transaction, payin_is_psbt,
    order_number, created_at, last_polled_at, note, local_status
  ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
''';

List<List<Object?>> _sourceOrders(File file) {
  final source = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    return [
      for (final row in source.select(
        'SELECT * FROM order_swaps ORDER BY local_id',
      ))
        row.values.toList(),
    ];
  } finally {
    source.close();
  }
}

Future<List<Map<String, dynamic>>> _destinationOrders(
  OrderSwapsDatabase database,
) async {
  final rows = await database
      .customSelect('SELECT * FROM order_swaps ORDER BY local_id')
      .get();
  return [for (final row in rows) row.data];
}

Future<List<String>> _destinationTables(GeneratedDatabase database) async {
  final rows = await database
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
      )
      .get();
  return [for (final row in rows) row.read<String>('name')];
}
