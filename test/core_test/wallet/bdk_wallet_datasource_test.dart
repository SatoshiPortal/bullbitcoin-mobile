// Regression test for a bug where `BdkWalletDatasource.buildPsbt` silently
// dropped manual UTXO selection and the RBF-off sequence flag.
//
// bdk_dart's `TxBuilder` is an IMMUTABLE builder: every method (`addUtxos`,
// `setExactSequence`, `feeAbsolute`, `unspendable`, ...) returns a brand new
// `TxBuilder` instance rather than mutating the receiver in place. Two call
// sites in `buildPsbt` called `txBuilder.addUtxos(...)` and
// `txBuilder.setExactSequence(...)` without reassigning the result, so both
// calls were silent no-ops: BDK picked inputs on its own regardless of the
// user's manual coin selection, and the RBF-off toggle never took effect.
//
// This test exercises the real production method end-to-end against a real
// (offline, in-process) BDK wallet — no network, no mocked repository — so
// it proves the actual `TxBuilder` wiring, not just that a mock was called
// with the right arguments.
//
// Setup, fully deterministic and offline:
//   1. A fixed BIP84 testnet wallet (the canonical
//      "abandon ... abandon about" test mnemonic) is used to derive a
//      public (watch-only) descriptor pair — exactly what
//      `BitcoinWalletRepository.buildPsbt` passes down in production.
//   2. The wallet is "funded" by hand-crafting a raw funding transaction
//      with two outputs (to two of the wallet's own addresses) and applying
//      it as an unconfirmed transaction via `Wallet.applyUnconfirmedTxs`.
//      This is the standard offline way to seed known, deterministic UTXOs
//      into a BDK wallet without hitting a real Electrum server.
//   3. `path_provider`'s method channel is mocked to a temp directory so
//      `BdkFacade`'s sqlite-file persister (production code, untouched)
//      works under `flutter test`.
import 'dart:io';
import 'dart:typed_data';

import 'package:bb_mobile/core/fees/domain/fees_entity.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_facade.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_wallet_datasource.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_model.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_utxo_model.dart';
import 'package:bb_mobile/core/wallet/domain/insufficient_funds_exception.dart';
import 'package:bull_sdk/bdk.dart' as bdk;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show Outpoint;

import 'support/electrum_fixture.dart';

// The canonical BIP39 test mnemonic ("abandon" x11 + "about"). Public
// knowledge, no funds, safe to hardcode.
const _testMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

// A well-known BIP173 test-vector P2WPKH testnet address, used only as an
// external send destination (not owned by the test wallet).
const _externalTestnetAddress = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

Uint8List _leUint32(int value) {
  final bytes = ByteData(4)..setUint32(0, value, Endian.little);
  return bytes.buffer.asUint8List();
}

Uint8List _leUint64(int value) {
  final bytes = ByteData(8)..setUint64(0, value, Endian.little);
  return bytes.buffer.asUint8List();
}

Uint8List _varInt(int value) {
  if (value < 0xfd) return Uint8List.fromList([value]);
  if (value <= 0xffff) {
    final bytes = ByteData(3)
      ..setUint8(0, 0xfd)
      ..setUint16(1, value, Endian.little);
    return bytes.buffer.asUint8List();
  }
  throw UnimplementedError('varint > 0xffff not needed for this test');
}

/// Hand-crafts a minimal, legacy-serialized (non-segwit) raw transaction
/// with one throwaway input (never meant to be valid/spendable — BDK's
/// `apply_unconfirmed_txs` doesn't validate it) and one output per entry in
/// [outputs]. Used to seed deterministic, known UTXOs into an otherwise
/// empty offline wallet.
Uint8List _buildFundingTx(List<({bdk.Script script, int amountSat})> outputs) {
  final bytes = BytesBuilder();
  bytes.add(_leUint32(2)); // version
  bytes.add(_varInt(1)); // 1 (fake) input
  bytes.add(Uint8List(32)); // prev txid (all-zero, never spent for real)
  bytes.add(_leUint32(0)); // prev vout
  bytes.add(_varInt(0)); // empty scriptSig
  bytes.add(_leUint32(0xFFFFFFFF)); // sequence
  bytes.add(_varInt(outputs.length));
  for (final output in outputs) {
    bytes.add(_leUint64(output.amountSat));
    final script = output.script.toBytes();
    bytes.add(_varInt(script.length));
    bytes.add(script);
  }
  bytes.add(_leUint32(0)); // locktime
  return bytes.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PublicBdkWalletModel walletModel;
  late String utxoLargeTxId;
  late int utxoLargeVout;

  const utxoLargeAmountSat = 200000;
  const utxoSmallAmountSat = 30000;
  // Both UTXOs share utxoLargeTxId (same funding tx); only vout differs.
  const utxoSmallVout = 1;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bdk_wallet_datasource_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return tempDir.path;
          }
          return null;
        });

    final mnemonic = bdk.Mnemonic.fromString(mnemonic: _testMnemonic);
    final secretKey = bdk.DescriptorSecretKey(
      networkKind: bdk.NetworkKind.test,
      mnemonic: mnemonic,
      password: null,
    );
    final external = bdk.Descriptor.newBip84(
      secretKey: secretKey,
      keychainKind: bdk.KeychainKind.external_,
      networkKind: bdk.NetworkKind.test,
    );
    final internal = bdk.Descriptor.newBip84(
      secretKey: secretKey,
      keychainKind: bdk.KeychainKind.internal,
      networkKind: bdk.NetworkKind.test,
    );

    walletModel =
        WalletModel.publicBdk(
              id: 'bdk-wallet-datasource-test',
              externalDescriptor: external.toString(),
              internalDescriptor: internal.toString(),
              isTestnet: true,
            )
            as PublicBdkWalletModel;

    // Build the wallet once here to fund it, then persist so the
    // datasource's own (separate) `BdkFacade.createWallet` call sees the
    // exact same UTXOs when the test invokes `buildPsbt`.
    final wallet = await BdkFacade.createWallet(walletModel);

    final addr0 = wallet.revealNextAddress(
      keychain: bdk.KeychainKind.external_,
    );
    final addr1 = wallet.revealNextAddress(
      keychain: bdk.KeychainKind.external_,
    );

    final fundingTxBytes = _buildFundingTx([
      (script: addr0.address.scriptPubkey(), amountSat: utxoLargeAmountSat),
      (script: addr1.address.scriptPubkey(), amountSat: utxoSmallAmountSat),
    ]);
    final fundingTx = bdk.Transaction(transactionBytes: fundingTxBytes);
    final fundingTxid = fundingTx.computeTxid().toString();

    wallet.applyUnconfirmedTxs(
      unconfirmedTxs: [
        bdk.UnconfirmedTx(
          tx: fundingTx,
          lastSeen: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      ],
    );

    // Sanity-check the funding actually landed before persisting, so a
    // failure here points clearly at the test's own setup rather than at
    // `buildPsbt`.
    final utxos = wallet.listUnspent();
    expect(
      utxos.length,
      2,
      reason: 'test setup: expected exactly 2 synthetic UTXOs after funding',
    );

    utxoLargeTxId = fundingTxid;
    utxoLargeVout = 0;

    await BdkFacade.saveWallet(wallet, walletModel.hexId);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'fee bumps exclude protected additional inputs before selection',
    () async {
      final wallet = await BdkFacade.createWallet(walletModel);
      String script(bdk.KeychainKind kind, int index) => wallet
          .peekAddress(keychain: kind, index: index)
          .address
          .scriptPubkey()
          .toBytes()
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
      final fixture = await ElectrumFixture.start({
        for (var i = 0; i < 6; i++)
          'ext$i': script(bdk.KeychainKind.external_, i),
        for (var i = 0; i < 3; i++)
          'int$i': script(bdk.KeychainKind.internal, i),
      });
      addTearDown(fixture.close);
      final phase = await fixture.load('S5-incoming-older-revealed', 1);
      final client = bdk.ElectrumClient(
        url: fixture.url,
        socks5: null,
        timeout: 5,
        retry: 0,
        validateDomain: false,
      );
      addTearDown(client.dispose);
      wallet.applyUpdate(
        update: client.fullScan(
          request: wallet.startFullScan().build(),
          stopGap: 20,
          batchSize: 50,
          fetchPrevTxouts: true,
        ),
      );
      await BdkFacade.saveWallet(wallet, walletModel.hexId);

      // Spend the original unconfirmed coin without change. The two confirmed
      // fixture outputs are the only eligible additional inputs for a bump.
      final original = (txId: utxoLargeTxId, vout: utxoLargeVout);
      final destination = bdk.Address(
        address: _externalTestnetAddress,
        network: bdk.Network.testnet,
      );
      final tx = bdk.TxBuilder()
          .addUtxos(
            outpoints: [
              bdk.OutPoint(
                txid: bdk.Txid.fromString(hex: original.txId),
                vout: original.vout,
              ),
            ],
          )
          .manuallySelectedOnly()
          .drainTo(script: destination.scriptPubkey())
          .feeAbsolute(feeAmount: bdk.Amount.fromSat(satoshi: 500))
          .finish(wallet: wallet)
          .extractTx();
      wallet.applyUnconfirmedTxs(
        unconfirmedTxs: [
          bdk.UnconfirmedTx(
            tx: tx,
            lastSeen: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          ),
        ],
      );
      await BdkFacade.saveWallet(wallet, walletModel.hexId);
      final candidates = {
        (txId: phase.ids['T1']!, vout: 0),
        (txId: phase.ids['T2']!, vout: 0),
      };
      Future<Set<Outpoint>> bump(Set<Outpoint> excluded) async {
        final psbt = await BdkWalletDatasource().createUnsignedReplaceByFeePsbt(
          excluded: excluded,
          txid: tx.computeTxid().toString(),
          feeRate: const RelativeFee(3000),
          wallet: walletModel,
        );
        return {
          for (final input in bdk.Psbt(psbtBase64: psbt).extractTx().input())
            (
              txId: input.previousOutput.txid.toString(),
              vout: input.previousOutput.vout,
            ),
        };
      }

      // Test both candidates independently of the native coin-selection order.
      for (final blocked in candidates) {
        expect(await bump({original, blocked}), {
          original,
          ...candidates.difference({blocked}),
        });
      }
      await expectLater(
        bump(candidates),
        throwsA(isA<bdk.CoinSelectionCreateTxException>()),
      );
      final reopened = await BdkFacade.createWallet(walletModel);
      expect(reopened.listLockedOutpoints(), isEmpty);
    },
  );

  test(
    'buildPsbt honors manual UTXO selection: a manually selected UTXO must '
    'be spendable even when every other UTXO is frozen/unspendable',
    () async {
      final datasource = BdkWalletDatasource();

      // The LARGE utxo (200k) is marked unspendable — i.e. excluded from
      // BDK's own automatic coin-selection pool. It is ALSO the one
      // manually `selected` here, which per BDK's documented semantics
      // forces it into the transaction as a mandatory input REGARDLESS of
      // the unspendable flag.
      //
      // NOTE: this selected-overrides-unspendable behavior is raw BDK
      // semantics that this datasource deliberately preserves as a thin
      // wrapper — it is the INVERSE of the app-level D7 invariant ("a
      // frozen coin must never be spendable"). D7 is enforced one layer
      // up: BitcoinWalletRepository.buildPsbt strips selected ∩
      // unspendable before calling down (see
      // bitcoin_wallet_repository_test.dart), and
      // PrepareBitcoinSendUsecase additionally strips frozen coins from
      // the selection. The combination is exploited here ONLY because it
      // is a deterministic discriminator for the addUtxos-reassignment
      // regression, with no dependency on BDK's coin-selection
      // heuristics.
      //
      // The only utxo left in the automatic pool is the SMALL one (30k),
      // which alone cannot cover the 150k send. This makes the two code
      // paths unambiguous, with no dependency on BDK's coin-selection
      // tie-breaking heuristics:
      //   * Fixed code: `addUtxos` really runs, forcing the large utxo in
      //     -> the build succeeds and spends it.
      //   * Buggy code (return value of `addUtxos` discarded): no utxo is
      //     forced in; BDK's automatic selection is left with only the
      //     30k utxo, which can't cover 150k -> the build throws.
      const sendAmountSat = 150000; // only the large (200k) utxo covers this
      final psbt = await datasource.buildPsbt(
        wallet: walletModel,
        address: _externalTestnetAddress,
        amountSat: sendAmountSat,
        networkFee: const NetworkFee.relativeSatPerKwu(1000), // 4 sat/vB
        unspendable: [(txId: utxoLargeTxId, vout: utxoLargeVout)],
        selected: [
          WalletUtxoModel.bitcoin(
            txId: utxoLargeTxId,
            vout: utxoLargeVout,
            amountSat: BigInt.from(utxoLargeAmountSat),
            scriptPubkey: Uint8List(0),
            address: '',
            isExternalKeyChain: true,
          ),
        ],
        replaceByFee: true,
      );

      final tx = bdk.Psbt(psbtBase64: psbt).extractTx();
      final spendsLargeUtxo = tx.input().any(
        (input) =>
            input.previousOutput.txid.toString() == utxoLargeTxId &&
            input.previousOutput.vout == utxoLargeVout,
      );

      expect(
        spendsLargeUtxo,
        isTrue,
        reason:
            'the manually selected UTXO must be forced into the built '
            'transaction even though it is also marked unspendable for '
            "BDK's own automatic selection",
      );
    },
  );

  test(
    'buildPsbt sets a non-RBF sequence when replaceByFee is false',
    () async {
      final datasource = BdkWalletDatasource();

      final psbt = await datasource.buildPsbt(
        wallet: walletModel,
        address: _externalTestnetAddress,
        amountSat: 25000,
        networkFee: const NetworkFee.relativeSatPerKwu(1000),
        selected: [
          WalletUtxoModel.bitcoin(
            txId: utxoLargeTxId,
            vout: utxoLargeVout,
            amountSat: BigInt.from(utxoLargeAmountSat),
            scriptPubkey: Uint8List(0),
            address: '',
            isExternalKeyChain: true,
          ),
        ],
        replaceByFee: false,
      );

      final tx = bdk.Psbt(psbtBase64: psbt).extractTx();
      final selectedInput = tx.input().firstWhere(
        (input) =>
            input.previousOutput.txid.toString() == utxoLargeTxId &&
            input.previousOutput.vout == utxoLargeVout,
      );

      expect(selectedInput.sequence, 0xFFFFFFFE);
    },
  );

  test(
    'buildPsbt keeps the default RBF sequence when replaceByFee is true',
    () async {
      final datasource = BdkWalletDatasource();

      final psbt = await datasource.buildPsbt(
        wallet: walletModel,
        address: _externalTestnetAddress,
        amountSat: 25000,
        networkFee: const NetworkFee.relativeSatPerKwu(1000),
        selected: [
          WalletUtxoModel.bitcoin(
            txId: utxoLargeTxId,
            vout: utxoLargeVout,
            amountSat: BigInt.from(utxoLargeAmountSat),
            scriptPubkey: Uint8List(0),
            address: '',
            isExternalKeyChain: true,
          ),
        ],
        replaceByFee: true,
      );

      final tx = bdk.Psbt(psbtBase64: psbt).extractTx();
      final selectedInput = tx.input().firstWhere(
        (input) =>
            input.previousOutput.txid.toString() == utxoLargeTxId &&
            input.previousOutput.vout == utxoLargeVout,
      );

      expect(selectedInput.sequence, 0xFFFFFFFD);
    },
  );

  // BDK has two exception types for a shortfall and doesn't say which it uses
  // when, so these pin it against the real builder: either must arrive as
  // InsufficientFundsException.
  test(
    'buildPsbt reports more than the whole balance as insufficient funds',
    () async {
      final datasource = BdkWalletDatasource();

      await expectLater(
        datasource.buildPsbt(
          wallet: walletModel,
          address: _externalTestnetAddress,
          amountSat: utxoLargeAmountSat + utxoSmallAmountSat + 10000,
          networkFee: const NetworkFee.relativeSatPerKwu(1000),
        ),
        throwsA(isA<InsufficientFundsException>()),
      );
    },
  );

  // The amount fits the picked coin but not the fee. The large coin must be
  // unspendable too: `addUtxos` only makes a coin required, so BDK would
  // otherwise top the transaction up from it and never fall short.
  test(
    'buildPsbt reports a fee-only shortfall as insufficient funds',
    () async {
      final datasource = BdkWalletDatasource();

      await expectLater(
        datasource.buildPsbt(
          wallet: walletModel,
          address: _externalTestnetAddress,
          amountSat: utxoSmallAmountSat,
          networkFee: const NetworkFee.relativeSatPerKwu(1000),
          selected: [
            WalletUtxoModel.bitcoin(
              txId: utxoLargeTxId,
              vout: utxoSmallVout,
              amountSat: BigInt.from(utxoSmallAmountSat),
              scriptPubkey: Uint8List(0),
              address: '',
              isExternalKeyChain: true,
            ),
          ],
          unspendable: [(txId: utxoLargeTxId, vout: utxoLargeVout)],
        ),
        throwsA(isA<InsufficientFundsException>()),
      );
    },
  );
}
