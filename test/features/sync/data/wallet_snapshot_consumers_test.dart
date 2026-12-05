import 'package:transactions/testing.dart';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, Err, Ok;
import 'package:sync/sync.dart' as sync;
import 'package:sync/testing.dart';
import 'package:sync/write.dart' show committedOwnership;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final key = sync.WalletKey(id: 'values', network: BitcoinNetwork.testnet);
  // BIP173 test vector: a testnet P2WPKH address.
  const address = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';
  final script = (sync.bitcoinAddressScript(
    address,
    BitcoinNetwork.testnet,
  ) as Ok<Uint8List, sync.SyncFailure>).value;

  sync.BitcoinOutput output(
    int vout,
    int sats, {
    bool own = false,
    String? to,
  }) => sync.BitcoinOutput(
    vout: vout,
    valueSat: BigInt.from(sats),
    scriptPubkey: Uint8List.fromList([vout]),
    address: to,
    isOwn: own,
    isChange: false,
  );

  sync.BitcoinTransaction tx(
    String txid, {
    List<sync.BitcoinInput> inputs = const [],
    required List<sync.BitcoinOutput> outputs,
    required int sent,
    required int received,
    int? fee = 100,
  }) => sync.BitcoinTransaction(
    txid: txid,
    feeSat: fee,
    vsize: 141,
    confirmationTime: null,
    inputs: inputs,
    outputs: outputs,
    sentSat: sent,
    receivedSat: received,
    isExplicitlyRbf: false,
  );

  Future<sync.Wallet> load(
    sync.WalletKey key, {
    List<sync.ChainTransaction> transactions = const [],
    List<Uint8List> ownedScripts = const [],
  }) => testWallet(
    key: key,
    balances: sync.Balances(
      confirmedSat: BigInt.from(7),
      immatureSat: BigInt.zero,
      trustedPendingSat: BigInt.zero,
      untrustedPendingSat: BigInt.zero,
      spendableSat: BigInt.from(7),
      totalSat: BigInt.from(7),
    ),
    transactions: transactions,
    ownedScripts: ownedScripts,
  );

  test('a wallet that cannot load never reads as a zero balance', () async {
    final cold = await testWallet(
      key: key,
      load: false,
      frameFailure: () => const sync.SyncBusyFailure(),
    );
    expect(
      await cold.load(),
      isA<Err<sync.WalletRevision, sync.SyncFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<sync.SyncBusyFailure>(),
      ),
    );
    expect(cold.snapshot?.balances, isNull);
    expect((await load(key)).snapshot?.balances.totalSat, BigInt.from(7));
  });

  test('history shapes direction, ownership and the paid amount', () async {
    final transactions = [
      tx(
        'funding',
        outputs: [output(0, 1000, own: true), output(1, 50)],
        sent: 0,
        received: 1000,
      ),
      tx(
        'payment',
        inputs: [
          sync.BitcoinInput(
            previousOutput: (txId: 'funding', vout: 0),
            scriptSig: Uint8List(0),
          ),
        ],
        outputs: [
          output(0, 600, to: address),
          output(1, 300, own: true),
        ],
        sent: 1000,
        received: 300,
      ),
    ];
    final values = WalletHistoryDatasource(
      load: (key) async => Ok(await load(key, transactions: transactions)),
    );
    final history = (await values.getTransactions(key: key))
        .fold((value) => value, (failure) => fail(failure.logCode));
    final payment = history.firstWhere((tx) => tx.txId == 'payment');
    expect(payment.isIncoming, isFalse);
    expect(payment.isToSelf, isFalse);
    expect(payment.inputs.single.isOwn, isTrue);
    // What reached the recipient: sent - received - fee.
    expect(payment.amountSat, 600);
    final funding = history.firstWhere((tx) => tx.txId == 'funding');
    expect(funding.isIncoming, isTrue);
    expect(funding.amountSat, 1000);
    expect(
      (await values.getTransactions(key: key, toAddress: address))
          .fold((value) => value, (failure) => fail(failure.logCode))
          .map((tx) => tx.txId),
      ['payment'],
    );
  });

  test('an unpriced transaction fails history, not balances', () async {
    final transactions = [
      tx('foreign', outputs: [output(0, 5)], sent: 0, received: 5, fee: null),
    ];
    Future<sync.Wallet> withUnknownFee(sync.WalletKey key) =>
        load(key, transactions: transactions);
    final history = WalletHistoryDatasource(
      load: (key) async => Ok(await withUnknownFee(key)),
    );
    final result = await history.getTransactions(key: key);
    expect(
      result.fold((_) => null, (failure) => failure),
      isA<sync.SyncNeedsRepairFailure>(),
    );
    expect(
      (await withUnknownFee(key)).snapshot?.balances.totalSat,
      BigInt.from(7),
    );
  });

  test('address ownership comes from the exact index', () async {
    final owned = await load(key, ownedScripts: [script]);
    final foreign = await load(key);
    for (final (wallet, expected) in [(owned, true), (foreign, false)]) {
      final index = (await committedOwnership(wallet))
          .fold((value) => value, (failure) => fail(failure.logCode));
      expect(index.ownsScript(script), expected);
    }
  });

  test('exact ownership fails fast on Busy', () async {
    var reads = 0;
    final handle = await testWallet(
      key: key,
      load: false,
      frameFailure: () {
        reads++;
        return const sync.SyncBusyFailure();
      },
    );
    expect(
      await committedOwnership(handle),
      isA<Err<sync.OwnershipIndex, sync.SyncFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<sync.SyncBusyFailure>(),
      ),
    );
    expect(reads, 1);
  });
}
