// Regression tests for durable frozen-coin persistence across wallet reopen.
//
// BDK's outpoint locks are the native mirror that keeps a frozen coin out of
// coin selection; the drift freeze rows are the user's durable intent. These
// tests run against a real in-process BDK wallet (no network) and prove:
//   1. A freeze written through `BdkFrozenOutpoints` still locks the coin
//      after the wallet database is reopened, for both public and private
//      instances — the lock is persisted, not an in-memory accident.
//   2. Reconciling an empty freeze set releases only app-owned locks and
//      leaves a lock owned by another BDK user untouched.
//   3. Unfreezing removes the lock for good, so a later reopen sees none.

import 'dart:io';
import 'dart:typed_data';

import 'package:bb_mobile/core/storage/tables/wallet_metadata_table.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_facade.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_frozen_outpoints.dart';
import 'package:bb_mobile/core/wallet/data/datasources/wallet_metadata_datasource.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_metadata_model.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_model.dart';
import 'package:bb_mobile/core/wallet/domain/entities/wallet.dart';
import 'package:bull_sdk/bdk.dart' as bdk;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// The canonical BIP39 test mnemonic ("abandon" x11 + "about"). Public
// knowledge, no funds, safe to hardcode.
const _testMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

// Encodes as a bitcoin testnet BIP84 origin so WalletMetadataModel.isBitcoin
// decodes to true.
const _walletId = 'wpkh([73c5da0a/84h/1h/0h])';

class _MockMetadata extends Mock implements WalletMetadataDatasource {}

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
  final bytes = ByteData(3)
    ..setUint8(0, 0xfd)
    ..setUint16(1, value, Endian.little);
  return bytes.buffer.asUint8List();
}

/// Minimal legacy transaction paying [outputs], used to fund the wallet
/// without a Bitcoin node. The single input is a null prevout, which no
/// consensus check runs on here — BDK only records it as an unconfirmed tx.
Uint8List _buildFundingTx(List<({bdk.Script script, int amountSat})> outputs) {
  final bytes = BytesBuilder();
  bytes.add(_leUint32(2));
  bytes.add(_varInt(1));
  bytes.add(Uint8List(32));
  bytes.add(_leUint32(0));
  bytes.add(_varInt(0));
  bytes.add(_leUint32(0xFFFFFFFF));
  bytes.add(_varInt(outputs.length));
  for (final output in outputs) {
    bytes.add(_leUint64(output.amountSat));
    final script = output.script.toBytes();
    bytes.add(_varInt(script.length));
    bytes.add(script);
  }
  bytes.add(_leUint32(0));
  return bytes.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PublicBdkWalletModel walletModel;
  late PrivateBdkWalletModel privateModel;
  late String txId;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('frozen_reopen_test_');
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
              id: _walletId,
              externalDescriptor: external.toString(),
              internalDescriptor: internal.toString(),
              isTestnet: true,
            )
            as PublicBdkWalletModel;
    privateModel =
        WalletModel.privateBdk(
              id: _walletId,
              scriptType: ScriptType.bip84,
              mnemonic: _testMnemonic,
              isTestnet: true,
            )
            as PrivateBdkWalletModel;

    final wallet = await BdkFacade.createWallet(walletModel);
    final address = wallet.revealNextAddress(
      keychain: bdk.KeychainKind.external_,
    );
    final fundingTx = bdk.Transaction(
      transactionBytes: _buildFundingTx([
        (script: address.address.scriptPubkey(), amountSat: 200000),
      ]),
    );
    txId = fundingTx.computeTxid().toString();
    wallet.applyUnconfirmedTxs(
      unconfirmedTxs: [
        bdk.UnconfirmedTx(
          tx: fundingTx,
          lastSeen: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      ],
    );
    await BdkFacade.saveWallet(wallet, walletModel.hexId);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('freeze survives reopen and unfreeze releases it', () async {
    final metadata = _MockMetadata();
    when(() => metadata.fetchAll()).thenAnswer(
      (_) async => [
        WalletMetadataModel(
          id: walletModel.id,
          masterFingerprint: '73c5da0a',
          xpubFingerprint: 'deadbeef',
          isEncryptedVaultTested: false,
          isPhysicalBackupTested: false,
          xpub: 'tpub-test',
          externalPublicDescriptor: walletModel.externalDescriptor,
          internalPublicDescriptor: walletModel.internalDescriptor,
          signer: Signer.local,
          isDefault: true,
        ),
      ],
    );
    final freeze = BdkFrozenOutpoints(metadata);
    final coin = (txId: txId, vout: 0);
    await freeze.reconcile([
      (walletId: walletModel.id, txId: coin.txId, vout: coin.vout),
    ]);

    Set<(String, int)> locksOf(bdk.Wallet wallet) => {
      for (final point in wallet.listLockedOutpoints())
        (point.txid.toString(), point.vout),
    };

    final reopened = await BdkFacade.createWallet(walletModel);
    expect(locksOf(reopened), contains((txId, 0)));
    reopened.dispose();

    final private = await BdkFacade.createPrivateWallet(privateModel);
    expect(locksOf(private), contains((txId, 0)));
    private.dispose();

    // Another BDK user locks a coin the app never claimed; reconcile must not
    // touch it. The outpoint need not exist to be lockable.
    const foreignTxId =
        '2222222222222222222222222222222222222222222222222222222222222222';
    final owner = await BdkFacade.createWallet(walletModel);
    owner.lockOutpoint(
      outpoint: bdk.OutPoint(
        txid: bdk.Txid.fromString(hex: foreignTxId),
        vout: 0,
      ),
    );
    await BdkFacade.saveWallet(owner, walletModel.hexId);
    owner.dispose();

    await freeze.reconcile([]);
    final after = await BdkFacade.createWallet(walletModel);
    expect(locksOf(after), isNot(contains((txId, 0))));
    expect(locksOf(after), contains((foreignTxId, 0)));
    after.dispose();

    // The BDK database still loads after the custom claim table was used.
    expect(
      await File(
        await BdkFacade.walletDatabasePath(walletModel.hexId),
      ).exists(),
      isTrue,
    );
  });
}
