import 'dart:io';
import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/src/data/datasources/spend_gate_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/write/datasources/bdk_wallet_store_datasource.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;
import 'package:sync/write.dart';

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

void main() {
  late Directory dir;
  late ForegroundStores stores;
  late BitcoinWalletDescriptor descriptor;
  late SqliteFundingReservations funding;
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
    ok(await stores.writer.create(descriptor.key, expectedGeneration: 0));
    onStore((wallet) {
      final scripts = [
        for (var index = 0; index < 2; index++)
          wallet
              .peekAddress(keychain: bdk.KeychainKind.external_, index: index)
              .address
              .scriptPubkey()
              .toBytes(),
      ];
      wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [
          bdk.UnconfirmedTx(
            tx: fundingTransaction(scripts, [1000000, 400000]),
            lastSeen: 1,
          ),
        ],
      );
    });
  });

  tearDown(() async {
    await stores.close();
    funding.close();
    dir.deleteSync(recursive: true);
  });

  Future<int> generation() async =>
      ok(await stores.revisions.read(descriptor.key)).stamp.generation;

  test(
    'real BDK funding stays unfinalised and reserved through owner broadcast',
    () async {
      final key = descriptor.key;
      final owner = SpendOwner(protocol: 'ark', session: 'native-board');
      final sync = Sync.foreground(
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
        await generation(),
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
        ok(await stores.spend.build(key, await generation(), request)),
    ];
    final first = changeScript(previews.first);
    for (final preview in previews) {
      expect(changeScript(preview), first);
    }
    expect(changeIndex(), 0);

    // The 101st is signed and broadcast; a sync then sees it.
    final spend = ok(
      await stores.spend.build(key, await generation(), request),
    );
    expect(changeScript(spend), first);
    final signed = signWithVector(spend.encoded);
    final receipt = ok(
      await stores.spend.broadcast(spend.signed(SignedPsbt(signed))),
    );
    expect(receipt.durable, isTrue);
    final transaction = decodeBitcoinPsbt(signed);
    onStore(
      (wallet) => wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [
          bdk.UnconfirmedTx(
            tx: bdk.Transaction(transactionBytes: transaction.bytes),
            lastSeen: 2,
          ),
        ],
      ),
    );
    final gate = SpendGateStoreDatasource.openExisting(
      spendGateStorePath(dir.path),
    );
    try {
      gate.observed(descriptor, spend.revision.generation, {receipt.txid});
    } finally {
      gate.close();
    }

    // Thirty abandoned replacements, then their check.
    final bumps = [
      for (var i = 0; i < 30; i++)
        ok(
          await stores.spend.bump(
            key,
            await generation(),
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
}
