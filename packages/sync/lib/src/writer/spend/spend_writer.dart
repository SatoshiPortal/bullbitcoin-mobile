import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../../chain/electrum_chain.dart';
import '../../codec/bitcoin_transaction_decoder.dart';
import '../../domain/ports/funding_reservation_port.dart';
import '../../domain/ports/input_reservation_port.dart';
import '../../domain/ports/wallet_connection_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/spend.dart';
import '../../domain/sync_failure.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../../domain/wallet_values.dart';
import '../freeze_authority.dart';
import '../writer_session.dart';
import 'bitcoin_spend_ops.dart';
import 'liquid_spend_ops.dart';
import 'native_spend.dart';
import 'payjoin_spend_ops.dart';
import 'spend_admission.dart';
import 'spend_inspection_ops.dart';

/// Bounded read-only native operations available under an already-held
/// `WriterLock` inside `withRevisionAdmission`.
abstract interface class RevisionAdmission {
  WalletRevision get revision;

  @useResult
  Future<Result<bool, SyncFailure>> ownsScripts(List<Uint8List> scripts);

  @useResult
  Future<Result<List<BitcoinTransaction>, SyncFailure>>
  readConfirmedTransactions();

  @useResult
  Future<Result<bool, SyncFailure>> hasUnconfirmedTransaction(String txid);
}

/// Sends a signed transaction and returns its txid. Production uses the
/// owner's connection port; tests substitute it.
typedef SpendTransport = Future<Result<String, SyncFailure>> Function(
  SignedTransaction transaction,
  Network network,
);

/// What a wallet handle may ask of the spend writer. Implemented by
/// [SpendWriter]; a test wallet without native stores refuses everything.
abstract interface class WalletSpender {
  Future<Result<UnsignedSpend, SyncFailure>> build(
    WalletKey key,
    WalletRevision revision,
    SpendRequest request,
  );
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  });
  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  );
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  );
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend);
  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  );
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  );
  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  );
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  );

  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  );
}

/// Native spends, as commands of the single writer.
///
/// Each command follows one order: health admission and generation check →
/// writer lock → durable intent → native wallet opened fresh from its store →
/// freezes and reservations read → one build → check of the effective inputs,
/// outputs, network and owner → persistence of the native changes, refused
/// build included → native close → release → hand-out. A persistence failure
/// never hands a transaction out; no native wallet outlives its command.
final class SpendWriter implements WalletSpender {
  void Function(WalletKey key)? onBroadcastAccepted;

  late final SpendAdmission _admission;
  late final BitcoinSpendOps _bitcoin;
  late final LiquidSpendOps _liquid;
  late final PayjoinSpendOps _payjoin;
  late final SpendInspectionOps _inspection;

  SpendWriter({
    required WriterSession session,
    required FreezeAuthority freezes,
    required InputReservationPort reservations,
    FundingReservationPort? fundingReservations,
    required NativeSpendSessions natives,
    required SpendTransport send,
    required bool Function() closed,
    this.onBroadcastAccepted,
  }) {
    _admission = SpendAdmission(
      session: session,
      freezes: freezes,
      reservations: reservations,
      natives: natives,
      closed: closed,
    );
    _bitcoin = BitcoinSpendOps(
      _admission,
      send,
      (key) => onBroadcastAccepted?.call(key),
    );
    _liquid = LiquidSpendOps(
      _admission,
      send,
      (key) => onBroadcastAccepted?.call(key),
    );
    _payjoin = PayjoinSpendOps(_admission, fundingReservations, _bitcoin);
    _inspection = SpendInspectionOps(_admission);
  }

  /// Clears an in-memory post-broadcast block after a settled sync.
  void clearUnpersistedBroadcast(WalletKey key) =>
      _admission.clearUnpersistedBroadcast(key);

  /// Broadcasts through the servers [connections] selects.
  static SpendTransport transport(WalletConnectionPort connections) =>
      (transaction, network) async => switch ((transaction, network)) {
        (SignedBitcoinTransaction(:final bytes), BitcoinNetwork network) =>
          broadcastBitcoinTransaction(
            bytes,
            network: network,
            connections: connections,
          ),
        (SignedPset(:final pset), LiquidNetwork network) =>
          broadcastLiquidTransaction(
            pset,
            network: network,
            connections: connections,
          ),
        _ => const Err(SyncInvalidTransactionFailure()),
      };

  @override
  Future<Result<UnsignedSpend, SyncFailure>> build(
    WalletKey key,
    WalletRevision revision,
    SpendRequest request,
  ) => _admission.run(key, revision, (record, descriptor) async {
    switch ((descriptor, request)) {
      case (
        final BitcoinWalletDescriptor bitcoin,
        final BitcoinSpendRequest request,
      ):
        _admission.admitBitcoinUnderLock(key, record, bitcoin);
        return _bitcoin.build(
          key,
          record,
          bitcoin,
          request,
          await _admission.policy(key, request.owner),
        );
      case (
        final LiquidWalletDescriptor liquid,
        final LiquidSpendRequest request,
      ):
        return _liquid.build(key, record, liquid, request);
      case _:
        throw const WriterRefusal(SyncUnsupportedNetworkFailure());
    }
  }, checkSpendHealth: key.network is BitcoinNetwork);

  @override
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  }) => _payjoin.prepareFunding(key, revision, request, context: context);

  /// Publishes a protocol reservation while the exact coins are still
  /// admitted. The callback must only write to Payjoin's local store.
  Future<Result<void, SyncFailure>> reservePayjoinInputs(
    WalletKey key,
    Set<Outpoint> inputs,
    String sessionId,
    Future<void> Function() persist, {
    WalletRevision? expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _payjoin.reservePayjoinInputs(
    key,
    inputs,
    sessionId,
    persist,
    expectedLifecycle: expectedLifecycle,
    catalogueIsCurrent: catalogueIsCurrent,
  );

  @override
  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  ) => _bitcoin.bump(key, revision, request);

  @override
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  ) => _liquid.consolidate(key, revision, request);

  @override
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  ) => _bitcoin.originalSignatures(key, revision, txid);

  @override
  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  ) => _bitcoin.annotate(key, revision, psbt);

  @override
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  ) => _liquid.amountToAddress(key, revision, pset, address);

  @override
  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  ) => _liquid.effect(key, revision, pset);

  @override
  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  ) => _admission.check(key, revision);

  Future<Result<void, SyncFailure>> withRevisionAdmission(
    WalletKey key,
    Future<void> Function(RevisionAdmission) use,
  ) => _inspection.withRevisionAdmission(key, use);

  /// Checks native unspentness, freezes, and reservations for [selected] under
  /// short writer lock.
  Future<Result<void, SyncFailure>> checkBitcoinSelection(
    WalletKey key,
    Set<Outpoint> selected,
  ) => _inspection.checkBitcoinSelection(key, selected);

  /// Verifies under short writer lock that [outputs] pay [amountSat] to
  /// [recipientScript] and every non-recipient output script belongs to [key].
  Future<Result<bool, SyncFailure>> verifyBitcoinPayinOutputs(
    WalletKey key, {
    required Uint8List recipientScript,
    required int amountSat,
    required List<({Uint8List scriptPubkey, int valueSat})> outputs,
  }) => _inspection.verifyBitcoinPayinOutputs(
    key,
    recipientScript: recipientScript,
    amountSat: amountSat,
    outputs: outputs,
  );

  /// Under short writer lock, verifies [expectedLifecycle] if given, checks
  /// that all [psbt] inputs belong to [key], and reports script ownership for
  /// every [psbt] output (keyed by lowercase hex scriptPubkey).
  Future<
    Result<
      ({
        WalletRevision revision,
        bool ownsInputs,
        Map<String, bool> scriptOwnership,
      }),
      SyncFailure
    >
  >
  checkPsbtFunding(
    WalletKey key,
    String psbt, {
    WalletRevision? expectedLifecycle,
  }) => _inspection.checkPsbtFunding(
    key,
    psbt,
    expectedLifecycle: expectedLifecycle,
  );

  /// Loads the exact [OwnershipIndex] directly from BDK under short
  /// writer lock and health admission, without snapshot projections.
  Future<
    Result<({WalletRevision revision, OwnershipIndex ownership}), SyncFailure>
  >
  capturePayjoinOwnership(WalletKey key) =>
      _inspection.capturePayjoinOwnership(key);

  /// Verifies [expectedLifecycle] and [catalogueIsCurrent] under writer lock,
  /// then annotates [psbt] with this wallet's derivations.
  Future<Result<String, SyncFailure>> annotatePayjoin(
    WalletKey key,
    String psbt, {
    required WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => _payjoin.annotatePayjoin(
    key,
    psbt,
    expectedLifecycle: expectedLifecycle,
    catalogueIsCurrent: catalogueIsCurrent,
  );

  Future<bool> hasTransaction(WalletKey key, String txid) =>
      _admission.hasTransaction(key, txid);

  @override
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend) async {
    if (_admission.closed()) return const Err(SyncClosedFailure());
    final key = spend.key;
    switch ((key.network, spend.transaction)) {
      case (final BitcoinNetwork network, SignedPsbt(:final psbt)):
        final DecodedBitcoinTransaction decoded;
        try {
          decoded = decodeBitcoinPsbt(psbt);
        } on FormatException {
          return const Err(SyncInvalidTransactionFailure());
        }
        return _bitcoin.broadcast(
          spend,
          network,
          decoded.txid,
          decoded.inputs,
          SignedBitcoinTransaction(decoded.bytes),
        );
      case (
        final BitcoinNetwork network,
        final SignedBitcoinTransaction transaction,
      ):
        final DecodedBitcoinTransaction decoded;
        try {
          decoded = decodeBitcoinTransaction(transaction.bytes);
        } on FormatException {
          return const Err(SyncInvalidTransactionFailure());
        }
        return _bitcoin.broadcast(
          spend,
          network,
          decoded.txid,
          decoded.inputs,
          transaction,
        );
      case (final LiquidNetwork network, final SignedPset transaction):
        return _liquid.broadcast(spend, network, transaction);
      case _:
        return const Err(SyncInvalidTransactionFailure());
    }
  }

  /// Waits for spend/admission requests in flight before stores close.
  Future<void> close() => _admission.close();
}
