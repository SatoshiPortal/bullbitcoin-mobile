import 'dart:io';

import 'package:legacy_storage/owner_database.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:swaps/src/orders/data/order_swaps_database.dart';
import 'package:swaps/src/orders/data/order_swaps_store.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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

  test('the legacy import derives the chain-qualified network and copies '
      'unknown environments unchanged', () async {
    final destination = OrderSwapsDatabase(NativeDatabase.memory());
    addTearDown(destination.close);
    final directory = Directory.systemTemp.createTempSync('order_swaps_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/bullbitcoin_sqlite.sqlite');

    // The owning schema, with the legacy column name instead of `network`.
    final ddl =
        (await destination
                .customSelect(
                  "SELECT sql FROM sqlite_master WHERE name = 'order_swaps'",
                )
                .getSingle())
            .read<String>('sql');
    final source = sqlite3.open(file.path);
    source.execute(ddl.replaceAll('"network"', '"environment"'));
    const insert =
        'INSERT INTO order_swaps (local_id, purpose, environment, '
        'in_network, out_network, is_in_amount_fixed, requested_amount_sat, '
        'destination, fallback, created_at, local_status) '
        'VALUES (?, ?, ?, ?, ?, 0, 1000, ?, ?, ?, ?)';
    const createdAt = '2026-01-01T00:00:00.000Z';
    for (final (id, environment, inNetwork, outNetwork) in [
      ('legacy-mainnet-btc', 'mainnet', 'bitcoin', 'lightning'),
      ('legacy-testnet-btc', 'testnet', 'bitcoin', 'liquid'),
      ('legacy-mainnet-liquid', 'mainnet', 'liquid', 'bitcoin'),
      ('legacy-testnet-liquid', 'testnet', 'lightning', 'liquid'),
      ('legacy-unknown', 'legacy-value', 'bitcoin', 'liquid'),
    ]) {
      source.execute(insert, [
        id,
        'transfer',
        environment,
        inNetwork,
        outNetwork,
        'destination',
        'fallback',
        createdAt,
        'creating',
      ]);
    }
    source.close();

    final copy = (OrderSwapsStore.participant(
      file,
    ) as ProjectedOwner<OrderSwapsDatabase>).tables.single;
    final copied = await readStandaloneSource(file, (source) async {
      if (source == null) fail('The standalone source must be readable');
      return copy.copyAndVerify(source, destination);
    });
    expect(copied, isTrue);

    final rows = await destination
        .customSelect(
          'SELECT local_id, network FROM order_swaps ORDER BY local_id',
        )
        .get();
    expect(
      {
        for (final row in rows)
          row.read<String>('local_id'): row.read<String>('network'),
      },
      {
        'legacy-mainnet-btc': 'bitcoinMainnet',
        'legacy-testnet-btc': 'bitcoinTestnet',
        'legacy-mainnet-liquid': 'liquidMainnet',
        'legacy-testnet-liquid': 'liquidTestnet',
        'legacy-unknown': 'legacy-value',
      },
    );
  });
}
