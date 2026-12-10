import 'dart:typed_data';

import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/src/data/write/spend/native_spend.dart';

/// The SDK sessions, with the signature check of the original answered
/// valid: its verifier lives in the Rust library unit tests do not build.
final class VerifiedSpendSessions implements NativeSpendSessions {
  final SdkSpendSessions _sdk;
  VerifiedSpendSessions(String root) : _sdk = SdkSpendSessions(root);

  @override
  Future<NativeBitcoinSpend> bitcoin(
    BitcoinWalletDescriptor descriptor,
  ) async => _Verified(await _sdk.bitcoin(descriptor));

  @override
  Future<NativeLiquidSpend> liquid(LiquidWalletDescriptor descriptor) =>
      _sdk.liquid(descriptor);

  @override
  List<Outpoint> psetInputs(String pset) => _sdk.psetInputs(pset);

  @override
  Future<Result<LiquidNetwork, SyncFailure>> liquidAddressNetwork(
    String address,
  ) => _sdk.liquidAddressNetwork(address);
}

final class _Verified implements NativeBitcoinSpend {
  final NativeBitcoinSpend _native;
  _Verified(this._native);

  @override
  Future<SignatureCheck> originalSignatures(String txid) async =>
      _native.transactionInputs(txid) == null
      ? SignatureCheck.unverifiable
      : SignatureCheck.valid;

  @override
  Set<Outpoint> unspent() => _native.unspent();
  @override
  List<Outpoint>? transactionInputs(String txid) =>
      _native.transactionInputs(txid);
  @override
  BuiltTransaction build(BitcoinSpendRequest request, Set<Outpoint> excluded) =>
      _native.build(request, excluded);
  @override
  BuiltTransaction bumpFee(String txid, SpendFeeRate fee) =>
      _native.bumpFee(txid, fee);
  @override
  bool paysAsRequested(String psbt, BitcoinSpendRequest request) =>
      _native.paysAsRequested(psbt, request);
  @override
  bool keepsPayees(String psbt, String txid) => _native.keepsPayees(psbt, txid);
  @override
  String annotate(String psbt) => _native.annotate(psbt);
  @override
  void applyUnconfirmedTx(
    Uint8List transactionBytes, {
    required int lastSeenEpochSeconds,
  }) => _native.applyUnconfirmedTx(
    transactionBytes,
    lastSeenEpochSeconds: lastSeenEpochSeconds,
  );
  @override
  int? unconfirmedLastSeen(String txid) => _native.unconfirmedLastSeen(txid);
  @override
  bool hasTx(String txid) => _native.hasTx(txid);
  @override
  Set<Outpoint> lockedOutpoints() => _native.lockedOutpoints();
  @override
  Set<Outpoint> ownedOutputs() => _native.ownedOutputs();
  @override
  void lock(Outpoint outpoint) => _native.lock(outpoint);
  @override
  void unlock(Outpoint outpoint) => _native.unlock(outpoint);
  @override
  bool persist() => _native.persist();
  @override
  void close() => _native.close();
  @override
  bool hasUnconfirmedTx(String txid) => _native.hasUnconfirmedTx(txid);
  @override
  bool ownsScripts(List<Uint8List> scripts) => _native.ownsScripts(scripts);
  @override
  List<BitcoinTransaction> confirmedTransactions() =>
      _native.confirmedTransactions();
  @override
  OwnershipIndex ownershipIndex(WalletRevision revision) =>
      _native.ownershipIndex(revision);
}

final class NoInputReservations implements InputReservationPort {
  @override
  Future<Result<List<InputReservation>, SyncFailure>> reservations() async =>
      const Ok([]);
}

/// A transaction paying [amounts] to [scripts], from an unknown outpoint.
bdk.Transaction fundingTransaction(List<Uint8List> scripts, List<int> amounts) {
  final bytes = BytesBuilder()
    ..add([2, 0, 0, 0, 1])
    ..add(List.filled(32, 0x11))
    ..add([0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, scripts.length]);
  for (var index = 0; index < scripts.length; index++) {
    final value = ByteData(8)..setUint64(0, amounts[index], Endian.little);
    bytes
      ..add(value.buffer.asUint8List())
      ..add([scripts[index].length])
      ..add(scripts[index]);
  }
  bytes.add([0, 0, 0, 0]);
  return bdk.Transaction(transactionBytes: bytes.toBytes());
}

/// Signs [psbt] with the published vector's keys, in memory.
String signWithVector(String psbt) {
  final mnemonic = bdk.Mnemonic.fromString(
    mnemonic:
        'abandon abandon abandon abandon abandon abandon abandon abandon '
        'abandon abandon abandon about',
  );
  final secret = bdk.DescriptorSecretKey(
    networkKind: bdk.NetworkKind.test,
    mnemonic: mnemonic,
    password: null,
  );
  bdk.Descriptor derive(bdk.KeychainKind keychain) => bdk.Descriptor.newBip84(
    secretKey: secret,
    keychainKind: keychain,
    networkKind: bdk.NetworkKind.test,
  );
  final persister = bdk.Persister.newInMemory();
  final wallet = bdk.Wallet(
    descriptor: derive(bdk.KeychainKind.external_),
    changeDescriptor: derive(bdk.KeychainKind.internal),
    network: bdk.Network.regtest,
    persister: persister,
    lookahead: 25,
  );
  final parsed = bdk.Psbt(psbtBase64: psbt);
  try {
    wallet.sign(
      psbt: parsed,
      signOptions: bdk.SignOptions(
        trustWitnessUtxo: true,
        allowAllSighashes: false,
        tryFinalize: true,
        signWithTapInternalKey: false,
        allowGrinding: true,
      ),
    );
    return parsed.serialize();
  } finally {
    parsed.dispose();
    wallet.dispose();
    persister.dispose();
    secret.dispose();
    mnemonic.dispose();
  }
}
