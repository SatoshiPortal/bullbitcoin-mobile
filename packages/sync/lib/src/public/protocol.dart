import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../data/write/spend/spend_writer.dart';
import '../domain/ports/funding_reservation_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_values.dart';
import 'sync.dart' show Sync, SyncInternalAccess;

/// Protocol-only operations on [Sync] for Spend, Payjoin, and Ark.
extension SyncProtocol on Sync {
  /// Runs the durable callback under the normal spend/writer health admission.
  /// Only the bounded [RevisionAdmission] handle is lent; the lease closes
  /// before this returns. The callback must not reenter Sync or close this
  /// runtime, sign, do network work, or detach work. Its exceptions propagate
  /// unchanged.
  @useResult
  Future<Result<void, SyncFailure>> withRevisionAdmission(
    WalletKey key,
    Future<void> Function(RevisionAdmission) use,
  ) => internalWithRevisionAdmission(key, use);

  /// Checks native unspentness, freezes, and reservations for [selected] under
  /// short [WriterLock].
  @useResult
  Future<Result<void, SyncFailure>> checkBitcoinSelection(
    WalletKey key,
    Set<Outpoint> selected,
  ) => internalCheckBitcoinSelection(key, selected);

  /// Verifies under short [WriterLock] that [outputs] pay [amountSat] to
  /// [recipientScript] and every non-recipient output script belongs to [key].
  @useResult
  Future<Result<bool, SyncFailure>> verifyBitcoinPayinOutputs(
    WalletKey key, {
    required Uint8List recipientScript,
    required int amountSat,
    required List<({Uint8List scriptPubkey, int valueSat})> outputs,
  }) => internalVerifyBitcoinPayinOutputs(
    key,
    recipientScript: recipientScript,
    amountSat: amountSat,
    outputs: outputs,
  );

  /// Under short [WriterLock], verifies [expectedLifecycle] if given, checks
  /// that all [psbt] inputs belong to [key], and reports script ownership for
  /// every [psbt] output (keyed by lowercase hex scriptPubkey).
  @useResult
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
  }) =>
      internalCheckPsbtFunding(key, psbt, expectedLifecycle: expectedLifecycle);

  /// Loads the exact [OwnershipIndex] directly from BDK under short
  /// [WriterLock] and health admission.
  @useResult
  Future<
    Result<({WalletRevision revision, OwnershipIndex ownership}), SyncFailure>
  >
  capturePayjoinOwnership(WalletKey key) =>
      internalCapturePayjoinOwnership(key);

  /// Verifies [expectedLifecycle] and [catalogueIsCurrent] under [WriterLock],
  /// then annotates [psbt] with this wallet's derivations.
  @useResult
  Future<Result<String, SyncFailure>> annotatePayjoin(
    WalletKey key,
    String psbt, {
    required WalletRevision expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => internalAnnotatePayjoin(
    key,
    psbt,
    expectedLifecycle: expectedLifecycle,
    catalogueIsCurrent: catalogueIsCurrent,
  );

  /// Called before a Payjoin terminal transition releases owned-input guards.
  @useResult
  Future<Result<bool, SyncFailure>> protectObservedSpend(
    WalletKey key,
    String txid,
  ) => internalProtectObservedSpend(key, txid);

  /// Serializes local Payjoin reservation writes with ordinary Bitcoin
  /// broadcasts and user freezes. [persist] must not call Sync or the relay.
  @useResult
  Future<Result<void, SyncFailure>> reservePayjoinInputs(
    WalletKey key, {
    required Set<Outpoint> inputs,
    required String sessionId,
    required Future<void> Function() persist,
    WalletRevision? expectedLifecycle,
    bool Function()? catalogueIsCurrent,
  }) => internalReservePayjoinInputs(
    key,
    inputs: inputs,
    sessionId: sessionId,
    persist: persist,
    expectedLifecycle: expectedLifecycle,
    catalogueIsCurrent: catalogueIsCurrent,
  );

  /// Privileged wallet composition must bind the exact same durable authority.
  bool usesFundingReservations(FundingReservationPort authority) =>
      internalUsesFundingReservations(authority);
}

/// Protocol lifecycle access on [WalletRevision].
extension WalletRevisionProtocol on WalletRevision {
  WalletLifecycleToken get lifecycle => internalWalletRevisionLifecycle(this);
}
