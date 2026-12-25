import 'dart:io';
import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/src/writer/writer_stores.dart';
import 'package:sync/setup.dart';
import 'package:sync/src/writer/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/src/writer/spend/native_spend.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart'
    show MemoryFreezeStore, openForegroundSyncForTesting;

import '../support/connections.dart';
import '../support/funding_reservations.dart';
import '../support/native_spend_fixture.dart';
import '../support/regtest_wallet.dart';

// The prototype's protocol on the real BDK builder: abandoned previews and
// bumps reveal no new change index, because each command opens the wallet
// fresh from its store. The funding transaction is synthetic and nothing
// reaches a network.

/// BIP173's regtest P2WPKH vector, outside the test wallet.
const _recipient = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
const _smallCoinSat = 400000;

void main() {
  late Directory dir;
  late ForegroundStores stores;
  late BitcoinWalletDescriptor descriptor;
  late SqliteFundingReservations funding;
  late Outpoint smallCoin;
  final sent = <SignedTransaction>[];

  T ok<T>(Result<T, SyncFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => fail('Unexpected ${failure.logCode}'),
  };

  /// Runs [body] on the store as a sync pass would, then persists.
  void onStore(void Function(bdk.Wallet wallet) body) {
    final store = BdkWalletStoreDatasource.load(
      nativeWalletStoragePath(dir.path, descriptor.key),
      descriptor,
    );
    try {
      body(store.wallet);
      store.persist();
    } finally {
      store.close();
    }
  }

  int? changeIndex() {
    int? index;
    onStore(
      (wallet) =>
          index = wallet.derivationIndex(keychain: bdk.KeychainKind.internal),
    );
    return index;
  }

  Uint8List changeScript(UnsignedSpend spend) {
    final recipient = bitcoinAddressScript(_recipient, BitcoinNetwork.regtest);
    final script = (recipient as Ok<Uint8List, SyncFailure>).value;
    return decodeBitcoinPsbt(spend.encoded).outputs
        .singleWhere(
          (output) =>
              output.scriptPubkey.length != script.length ||
              !Iterable.generate(script.length)
                  .every((i) => output.scriptPubkey[i] == script[i]),
        )
        .scriptPubkey;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('spend-native-');
    descriptor = regtestDescriptor();
    funding = SqliteFundingReservations('${dir.path}/funding.sqlite');
    sent.clear();
    stores = openForeground(
      documentsDirectory: dir.path,
      catalog: SingleWalletCatalog(descriptor),
      reservedAddresses: NoReservedAddresses(),
      freezes: MemoryFreezeStore(),
      inputReservations: NoInputReservations(),
      fundingReservations: funding,
      connections: FixtureConnections(const []),
      spendSessions: VerifiedSpendSessions(dir.path),
      spendTransport: (transaction, network) async {
        sent.add(transaction);
        return switch (transaction) {
          SignedBitcoinTransaction(:final bytes) => Ok(
            decodeBitcoinTransaction(bytes).txid,
          ),
          _ => const Err(SyncInvalidTransactionFailure()),
        };
      },
    );
    ok(await stores.writer.create(descriptor.key));
    onStore((wallet) {
      final scripts = [
        for (var index = 0; index < 2; index++)
          wallet
              .peekAddress(keychain: bdk.KeychainKind.external_, index: index)
              .address
              .scriptPubkey()
              .toBytes(),
      ];
      final tx = fundingTransaction(scripts, [1000000, _smallCoinSat]);
      smallCoin = (txId: tx.computeTxid().toString(), vout: 1);
      wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [bdk.UnconfirmedTx(tx: tx, lastSeen: 1)],
      );
    });
  });

  tearDown(() async {
    await stores.close();
    funding.close();
    dir.deleteSync(recursive: true);
  });

  Future<WalletRevision> revision() async =>
      ok(await stores.revisions.read(descriptor.key)).stamp;

  test('real BDK reports a 1-sat recipient as below dust', () async {
    final result = await stores.spend.build(
      descriptor.key,
      await revision(),
      BitcoinSpendRequest(
        recipients: [SpendRecipient(_recipient, amountSat: 1)],
        fee: SpendFeeRate(500),
      ),
    );
    expect(
      result,
      isA<Err<UnsignedSpend, SyncFailure>>()
          .having(
            (error) => error.failure.runtimeType.toString(),
            'failure type',
            'SyncOutputBelowDustFailure',
          )
          .having(
            (error) => error.failure.logCode,
            'code',
            'output_below_dust',
          ),
    );
  });

  test('real BDK keeps a manually selected input shortfall distinct', () async {
    final result = await stores.spend.build(
      descriptor.key,
      await revision(),
      BitcoinSpendRequest(
        recipients: [SpendRecipient(_recipient, amountSat: _smallCoinSat)],
        fee: SpendAbsoluteFee(1000),
        selected: [smallCoin],
        selectedOnly: true,
      ),
    );
    expect(
      result,
      isA<Err<UnsignedSpend, SyncFailure>>().having(
        (error) => error.failure,
        'failure',
        isA<SyncInsufficientFundsFailure>(),
      ),
    );
  });

  test(
    'real BDK absorbs dust change but refuses a dust drain output',
    () async {
      const fee = 1000;
      const amount = _smallCoinSat - fee - 100;
      final fixed = SpendRecipient(_recipient, amountSat: amount);
      Future<Result<UnsignedSpend, SyncFailure>> build(
        List<SpendRecipient> recipients,
      ) async => stores.spend.build(
        descriptor.key,
        await revision(),
        BitcoinSpendRequest(
          recipients: recipients,
          fee: SpendAbsoluteFee(fee),
          selected: [smallCoin],
          selectedOnly: true,
        ),
      );
      final withoutChange = ok(await build([fixed]));
      expect(withoutChange.inputs, [smallCoin]);
      expect(
        decodeBitcoinPsbt(withoutChange.encoded).outputs.single.valueSat,
        amount,
      );

      expect(
        await build([fixed, SpendRecipient(_recipient)]),
        isA<Err<UnsignedSpend, SyncFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<SyncInsufficientFundsFailure>(),
        ),
      );
    },
  );

  test(
    'a frozen selected input remains protected even with a dust recipient',
    () async {
      ok(
        await stores.freezes.freeze([
          FrozenOutpoint(smallCoin, origin: 'user'),
        ]),
      );
      final result = await stores.spend.build(
        descriptor.key,
        await revision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 1)],
          fee: SpendFeeRate(500),
          selected: [smallCoin],
          selectedOnly: true,
        ),
      );
      expect(
        result,
        isA<Err<UnsignedSpend, SyncFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<SyncProtectedInputsFailure>().having(
            (failure) => failure.frozen,
            'frozen',
            {smallCoin},
          ),
        ),
      );
    },
  );

  test(
    'real BDK funding stays unfinalised and reserved through owner broadcast',
    () async {
      final key = descriptor.key;
      final owner = SpendOwner(protocol: 'ark', session: 'native-board');
      final sync = openForegroundSyncForTesting(
        documentsDirectory: dir.path,
        catalog: SingleWalletCatalog(descriptor),
        reservedAddresses: NoReservedAddresses(),
        freezes: MemoryFreezeStore(),
        inputReservations: NoInputReservations(),
        fundingReservations: funding,
        connections: FixtureConnections(const []),
      );
      late UnsignedSpend spend;
      try {
        final wallet = ok(await sync.wallet(key));
        spend = ok(
          await wallet.tx.prepareFunding(
            BitcoinSpendRequest(
              recipients: [SpendRecipient(_recipient, amountSat: 10000)],
              fee: SpendFeeRate(500),
              owner: owner,
            ),
            context: 'board-output:0',
          ),
        );
      } finally {
        await sync.close();
      }
      final parsed = bdk.Psbt(psbtBase64: spend.encoded);
      try {
        expect(parsed.input(), isNotEmpty);
        for (final input in parsed.input()) {
          expect(input.finalScriptSig, isNull);
          expect(input.finalScriptWitness, isNull);
          expect(input.partialSigs, isEmpty);
          expect(input.witnessUtxo?.scriptPubkey.toBytes().take(2), [0, 20]);
        }
      } finally {
        parsed.dispose();
      }
      expect(funding.encoded, spend.encoded);
      final signed = signWithVector(spend.encoded);
      expect(
        decodeBitcoinPsbt(signed).txid,
        decodeBitcoinPsbt(spend.encoded).txid,
      );
      final attempted = await stores.spend.build(
        key,
        await revision(),
        BitcoinSpendRequest(
          recipients: [SpendRecipient(_recipient, amountSat: 10000)],
          fee: SpendFeeRate(500),
          selected: spend.inputs,
          selectedOnly: true,
        ),
      );
      expect(attempted, isA<Err<UnsignedSpend, SyncFailure>>());
      expect(
        (attempted as Err<UnsignedSpend, SyncFailure>).failure,
        isA<SyncProtectedInputsFailure>(),
      );
      final receipt = ok(
        await stores.spend.broadcast(spend.signed(SignedPsbt(signed))),
      );
      expect(receipt.durable, isTrue);
      expect(sent, hasLength(1));
    },
  );

  test('abandoned previews and bumps reveal no new change index', () async {
    final key = descriptor.key;
    final request = BitcoinSpendRequest(
      recipients: [SpendRecipient(_recipient, amountSat: 10000)],
      fee: SpendFeeRate(500),
    );
    final previews = [
      for (var i = 0; i < 100; i++)
        ok(await stores.spend.build(key, await revision(), request)),
    ];
    final first = changeScript(previews.first);
    for (final preview in previews) {
      expect(changeScript(preview), first);
    }
    expect(changeIndex(), 0);

    // The 101st is signed and broadcast; broadcast persists it to BDK directly.
    final spend = ok(await stores.spend.build(key, await revision(), request));
    expect(changeScript(spend), first);
    final signed = signWithVector(spend.encoded);
    final receipt = ok(
      await stores.spend.broadcast(spend.signed(SignedPsbt(signed))),
    );
    expect(receipt.durable, isTrue);
    final transaction = decodeBitcoinPsbt(signed);

    // Thirty abandoned replacements, then their check.
    final bumps = [
      for (var i = 0; i < 30; i++)
        ok(
          await stores.spend.bump(
            key,
            await revision(),
            BumpFeeRequest(txid: receipt.txid, fee: SpendFeeRate(2000 + i)),
          ),
        ),
    ];
    final bumpChange = changeScript(bumps.first);
    for (final bump in bumps) {
      expect(bump.replacing, receipt.txid);
      expect(bump.inputs, transaction.inputs);
      expect(changeScript(bump), bumpChange);
    }
    expect(changeIndex(), 1);
    expect(sent, hasLength(1));
  });

  test(
    'paysAsRequested requires excess on the drain recipient script itself',
    () async {
      final key = descriptor.key;
      final otherRecipient = ok(
        bitcoinScriptAddress(
          Uint8List.fromList([0x00, 0x14, ...List.filled(20, 0x11)]),
          BitcoinNetwork.regtest,
        ),
      );
      final fixedExcessPsbt = ok(
        await stores.spend.build(
          key,
          await revision(),
          BitcoinSpendRequest(
            recipients: [SpendRecipient(_recipient, amountSat: 15000)],
            fee: SpendFeeRate(500),
          ),
        ),
      ).encoded;
      final paidBothPsbt = ok(
        await stores.spend.build(
          key,
          await revision(),
          BitcoinSpendRequest(
            recipients: [
              SpendRecipient(_recipient, amountSat: 10000),
              SpendRecipient(otherRecipient, amountSat: 5000),
            ],
            fee: SpendFeeRate(500),
          ),
        ),
      ).encoded;

      final native = await SdkSpendSessions(dir.path).bitcoin(descriptor);
      try {
        // Excess on a fixed payee must not satisfy an unpaid drain recipient.
        expect(
          native.paysAsRequested(
            fixedExcessPsbt,
            BitcoinSpendRequest(
              recipients: [
                SpendRecipient(_recipient, amountSat: 10000),
                SpendRecipient(otherRecipient),
              ],
              fee: SpendFeeRate(500),
            ),
          ),
          isFalse,
        );
        expect(
          native.paysAsRequested(
            paidBothPsbt,
            BitcoinSpendRequest(
              recipients: [
                SpendRecipient(_recipient, amountSat: 10000),
                SpendRecipient(otherRecipient),
              ],
              fee: SpendFeeRate(500),
            ),
          ),
          isTrue,
        );
        // Same script as both fixed and drain requires strictly above fixed.
        expect(
          native.paysAsRequested(
            fixedExcessPsbt,
            BitcoinSpendRequest(
              recipients: [
                SpendRecipient(_recipient, amountSat: 15000),
                SpendRecipient(_recipient),
              ],
              fee: SpendFeeRate(500),
            ),
          ),
          isFalse,
        );
        expect(
          native.paysAsRequested(
            fixedExcessPsbt,
            BitcoinSpendRequest(
              recipients: [
                SpendRecipient(_recipient, amountSat: 10000),
                SpendRecipient(_recipient),
              ],
              fee: SpendFeeRate(500),
            ),
          ),
          isTrue,
        );
      } finally {
        native.close();
      }
    },
  );
}
