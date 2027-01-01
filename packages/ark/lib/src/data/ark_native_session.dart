import 'dart:typed_data';

import 'package:primitives/primitives.dart';

import '../../ark.dart';

/// Internal seam used by lifecycle tests. No native dependency in its types.
abstract interface class ArkNativeOpener {
  Future<ArkNativeSession> open({
    required ArkAccountConfig config,
    required String datadir,
    required String mnemonic,
    required Fingerprint childFingerprint,
    required Uri chainSource,
    required bool create,
    required String? expectedFingerprint,
    required bool nativePreviouslyAdmitted,
    required void Function() onNativeAdmission,
    required ArkStageRunner stages,
    required void Function() onOnchainOpened,
    required void Function(ArkRecoveryStatus recovery, String fingerprint)
    onOpened,
  });
  bool datadirExists(String datadir);

  /// Moves the native files of a wallet whose creation never finished out of the way. Deletes nothing.
  void setAside(String datadir);
}

abstract interface class ArkStageRunner {
  Future<T> run<T>(String name, Future<T> Function() action);
}

final class ArkStageDeferred implements Exception {
  const ArkStageDeferred();
}

final class ArkBoundaryException implements Exception {
  final ArkWalletFailure failure;
  const ArkBoundaryException(this.failure);
}

abstract interface class ArkNativeSession {
  Future<ArkSnapshot> observe({
    required ArkAccountId account,
    required int revision,
    required DateTime now,
    required Uri chainSource,
    required List<ArkOperation> operations,
    required ArkRecoveryStatus previousRecovery,
  });
  Future<void> synchronizeStage(String name);

  /// The VTXOs of the payments the library saved and has not finished: it can still spend them.
  Future<Set<String>> pendingPaymentInputs();
  Future<ArkQuote> estimate({
    required ArkSnapshot snapshot,
    required ArkQuoteRequest request,
    required String id,
    required Uri chainSource,
    required int configGeneration,
    required DateTime now,
  });
  Future<ArkOperation> execute(ArkQuote quote, String operationId);
  Future<List<String>> renewalCandidates();

  /// [vtxos], each marked with whether the server holds a refresh for it. Reads no network.
  Future<List<ArkVtxo>> markScheduledRefreshes(List<ArkVtxo> vtxos);
  Future<ArkBoardFundingDetails> boardFunding();
  Future<String> registerBoard(
    ArkRegisterBoard submission,
    ArkBoardFundingDetails funding,
  );

  /// Broadcasts what started exits can send. Returns the fees they wait for.
  Future<ArkExitFees> advanceExits();

  /// Broadcasts [exitTxid] with the signed [child] that pays for it. False when a coin of [child] was already spent.
  Future<bool> payExitFee(String exitTxid, Uint8List child);
  Future<ArkClaimTransaction> prepareClaim(ArkQuote quote);
  Future<ArkReceiveDestination> receive(ArkReceiveRequest request);

  /// When the Ark server schedules the next round, as reported by the server
  /// itself; each call is a live server request.
  Future<DateTime> nextRoundStart();
  Future<ArkOperation?> reconcile(ArkOperation operation);

  /// Releases all native handles before the account writer can be released.
  Future<void> close();
}

/// Native backend with independently resumable offboard checkpoints.
abstract interface class ArkNativeOffboardSession implements ArkNativeSession {}

/// Native backend that can price a board independently of VTXO freshness.
abstract interface class ArkNativeLiveBoardSession
    implements ArkNativeSession {}

/// Native backend that can register its wallet with a service that pays it.
abstract interface class ArkNativeIdentitySession implements ArkNativeSession {
  /// The first Ark address, derived now if none was shown yet, and the public descriptor of the on-chain account kept for such a service.
  Future<ArkIdentity> identity();

  /// [message] signed with the key of that Ark address, in hex.
  Future<String> signMessage(String message);
}

typedef ArkExpiryPayoutSweep = ({String txid, String raw, List<String> inputs});

/// Native backend whose server pays expired VTXOs to an on-chain address of its own.
abstract interface class ArkNativeExpiryPayoutSession
    implements ArkNativeSession {
  /// Whether the local inventory holds a VTXO the server paid out on-chain. Reads no network.
  Future<bool> hasPaidExpiryPayout();

  /// The address those payouts go to, or null when it does not hold its key.
  Future<String?> expiryPayoutAddress();

  /// Signs, without recording or broadcasting, one transaction that moves [outpoints] of the payout address to [destination]. Null when none is confirmed deeply enough or the fee would take them.
  Future<ArkExpiryPayoutSweep?> prepareExpiryPayoutSweep(
    List<String> outpoints,
    String destination,
  );
}

final class ArkClaimTransaction {
  final String rawTransaction;
  final String signedPsbt;
  final List<String> actualIds;
  final List<String> skippedIds;
  final Map<String, String> inputAmounts;
  final String fee;
  ArkClaimTransaction({
    required this.rawTransaction,
    required this.signedPsbt,
    required this.actualIds,
    required this.skippedIds,
    required this.inputAmounts,
    required this.fee,
  });
}
