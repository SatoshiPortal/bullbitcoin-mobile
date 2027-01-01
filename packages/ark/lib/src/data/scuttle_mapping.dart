import 'package:primitives/primitives.dart';

import '../../ark.dart';
import '../rust/api/payments.dart' as scuttle;
import '../rust/api/wallet.dart' as scuttle;
import 'ark_native_session.dart';

/// Scuttle reports the same `bark.*` subsystem names Bark does.
ArkMovementKind scuttleMovementKind(String subsystem) => switch (subsystem) {
  'bark.board' => ArkMovementKind.board,
  'bark.round' => ArkMovementKind.renewal,
  'bark.exit' => ArkMovementKind.exit,
  'bark.arkoor' ||
  'bark.offboard' ||
  'bark.lightning_send' => ArkMovementKind.payment,
  'bark.lightning_receive' => ArkMovementKind.lightningReceive,
  _ => ArkMovementKind.unknown,
};

ArkMovementStatus scuttleMovementStatus(scuttle.ScuttleMovementStatus status) =>
    switch (status) {
      scuttle.ScuttleMovementStatus.successful => ArkMovementStatus.successful,
      scuttle.ScuttleMovementStatus.pending => ArkMovementStatus.pending,
      scuttle.ScuttleMovementStatus.failed ||
      scuttle.ScuttleMovementStatus.canceled => ArkMovementStatus.failed,
    };

/// Includes the native Bitcoin transaction ID for boards and offboards, and who was paid.
ArkMovement projectScuttleMovement(scuttle.ScuttleMovement movement) {
  final isOnchainSend =
      movement.subsystem == 'bark.offboard' && movement.kind == 'send_onchain';
  return ArkMovement(
    id: movement.id.toString(),
    transactionId: movement.offboardTxid ?? movement.boardTxid,
    kind: scuttleMovementKind(movement.subsystem),
    status: scuttleMovementStatus(movement.status),
    direction: switch ((movement.subsystem, movement.kind)) {
      ('bark.arkoor', 'receive') ||
      ('bark.lightning_receive', 'receive') => ArkMovementDirection.incoming,
      ('bark.arkoor', 'send') ||
      ('bark.offboard', 'send_onchain') ||
      ('bark.lightning_send', 'send') => ArkMovementDirection.outgoing,
      _ => ArkMovementDirection.unknown,
    },
    amount: Sats.fromInt(
      // Scuttle's intended balance is the recipient amount for send_onchain.
      // The effective balance includes the fee that Details itemizes below.
      isOnchainSend && movement.effectiveSats < 0
          ? movement.intendedSats.abs()
          : movement.effectiveSats.abs(),
    ),
    isOnchainSend: isOnchainSend,
    sentTo: [?movement.sentTo],
    receivedOn: [?movement.receivedOn],
    paymentHash: movement.paymentHash,
    paymentPreimage: movement.paymentPreimage,
    inputVtxoIds: movement.inputVtxoIds,
    outputVtxoIds: movement.outputVtxoIds,
    positiveEffectiveAmount: movement.effectiveSats > 0,
    fee: Sats(movement.feeSats),
    networkFee: switch (movement.boardNetworkFeeSats) {
      final sats? => Sats(sats),
      null => null,
    },
    createdAt: _seconds(movement.createdAt),
    completedAt: switch (movement.completedAt) {
      final at? => _seconds(at),
      null => null,
    },
  );
}

DateTime _seconds(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

DateTime scuttleRoundStart(BigInt seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000, isUtc: true);

/// A movement id as stored in `nativeReference` for Ark and bitcoin sends.
bool isScuttleMovementReference(String reference) =>
    RegExp(r'^[0-9]{1,10}$').hasMatch(reference);

/// Bark's mapping for a payment found in history. A failed movement can
/// follow consumed inputs, so it is never a proof of failure.
ArkOperationStatus scuttlePaymentMovementOutcome(
  scuttle.ScuttleMovementStatus status,
) => switch (status) {
  scuttle.ScuttleMovementStatus.successful => ArkOperationStatus.succeeded,
  scuttle.ScuttleMovementStatus.failed => ArkOperationStatus.outcomeUnknown,
  _ => ArkOperationStatus.pending,
};

/// The outcome of a payment whose reference was never stored, because the app stopped or the server was too slow. No other payment can use its VTXOs before it is settled, so a payment in history that used all of them is this one. A failed or canceled one can be an earlier payment that gave them back: it proves nothing.
ArkOperationStatus? scuttleUnreferencedPaymentOutcome(
  List<String> actualIds,
  List<scuttle.ScuttleMovement> history,
) {
  if (actualIds.isEmpty) return null;
  for (final movement in history) {
    // Ark and Lightning payments are both recorded as 'send'.
    if ((movement.kind != 'send' && movement.kind != 'send_onchain') ||
        !movement.inputVtxoIds.toSet().containsAll(actualIds)) {
      continue;
    }
    switch (movement.status) {
      case scuttle.ScuttleMovementStatus.pending:
      case scuttle.ScuttleMovementStatus.successful:
        return scuttlePaymentMovementOutcome(movement.status);
      case scuttle.ScuttleMovementStatus.failed:
      case scuttle.ScuttleMovementStatus.canceled:
        continue;
    }
  }
  return null;
}

ArkOperationStatus scuttleLightningSendOutcome(
  scuttle.ScuttleLightningSendStatus status,
) => switch (status) {
  scuttle.ScuttleLightningSendStatus.paid => ArkOperationStatus.succeeded,
  scuttle.ScuttleLightningSendStatus.inProgress => ArkOperationStatus.pending,
  scuttle.ScuttleLightningSendStatus.failed => ArkOperationStatus.failed,
  scuttle.ScuttleLightningSendStatus.unknown =>
    ArkOperationStatus.outcomeUnknown,
};

/// Whether `parsed` offers a valid option of the destination's kind and agrees
/// with the requested amount. Throws like Bark's estimate otherwise.
scuttle.ScuttlePaymentKind validateScuttlePaymentRequest(
  ArkPaymentDestination destination,
  Sats amount,
  scuttle.ScuttlePaymentRequest parsed,
) {
  final wanted = switch (destination.kind) {
    ArkDestinationKind.ark => scuttle.ScuttlePaymentKind.ark,
    ArkDestinationKind.bolt11 => scuttle.ScuttlePaymentKind.bolt11,
    ArkDestinationKind.bitcoin => scuttle.ScuttlePaymentKind.bitcoin,
  };
  final fixed = parsed.amountSats;
  if (!parsed.options.any((o) => o.valid && o.kind == wanted) ||
      (fixed != null && fixed != amount.value)) {
    throw const ArkBoundaryException(
      ArkValidationFailure(ArkFailureReason.validation),
    );
  }
  return wanted;
}

/// Checks a fee estimate the way Bark's estimate does and returns the VTXOs it
/// spends. A renewal must spend exactly the requested VTXOs.
List<String> validateScuttleEstimate({
  required scuttle.ScuttleFeeEstimate estimate,
  required int tip,
  required List<ArkVtxo> vtxos,
  required Sats? spendable,
  List<String>? renewalIds,
}) {
  if (estimate.netSats <= BigInt.zero) {
    throw const ArkBoundaryException(
      ArkValidationFailure(ArkFailureReason.validation),
    );
  }
  // Before the selection: Bark selects nothing for an amount it cannot cover.
  if (spendable == null || estimate.grossSats > spendable.value) {
    throw const ArkBoundaryException(ArkInsufficientFundsFailure());
  }
  final selected = estimate.vtxoIds;
  if (selected.isEmpty ||
      selected.toSet().length != selected.length ||
      !selected.every(
        (id) => vtxos.any((v) => v.id == id && v.eligibleAt(tip)),
      )) {
    throw const ArkBoundaryException(
      ArkValidationFailure(ArkFailureReason.invalidSelection),
    );
  }
  if (renewalIds != null &&
      (selected.toSet().difference(renewalIds.toSet()).isNotEmpty ||
          renewalIds.toSet().difference(selected.toSet()).isNotEmpty)) {
    throw const ArkBoundaryException(
      ArkValidationFailure(ArkFailureReason.invalidSelection),
    );
  }
  return selected;
}

/// bark0.8.1 VTXO dust is 330 sats, applied to Ark-bound amounts.
const scuttleVtxoDust = 330;

bool isScuttleDust(BigInt net) => net < BigInt.from(scuttleVtxoDust);

/// The VTXOs a round holds or is about to take. A delegated refresh that waits for a later height holds none: the wallet keeps one scheduled ahead of every VTXO's expiry, and its inputs stay spendable until the server runs it.
Set<String> scuttleRoundInputs(List<scuttle.ScuttleRoundState> rounds) => {
  for (final round in rounds)
    if (round.scheduledHeight == null) ...round.inputVtxoIds,
};

/// [vtxos], each marked with whether the server holds a refresh for it, at a later height or in the next round. A refresh is gone from the server once one of its inputs is, and one the server missed counts for nothing.
List<ArkVtxo> markScuttleScheduledRefreshes(
  List<ArkVtxo> vtxos,
  List<scuttle.ScuttleRoundState> rounds,
) {
  final held = {
    for (final v in vtxos)
      if (v.state == ArkVtxoState.spendable || v.state == ArkVtxoState.locked)
        v.id,
  };
  final scheduled = {
    for (final round in rounds)
      if (round.inputVtxoIds.every(held.contains)) ...round.inputVtxoIds,
  };
  return [
    for (final v in vtxos)
      v.withRefreshScheduled(scheduled.contains(v.id) && !v.refreshMissed),
  ];
}

/// What the VTXOs still need: nothing while the server holds a refresh for each. One is due once the time of its refresh has come and none is scheduled for it.
ArkRenewalStatus scuttleRenewalStatus(
  List<ArkVtxo> vtxos,
  List<scuttle.ScuttleRoundState> rounds,
  int tipHeight,
) {
  if (scuttleRoundInputs(rounds).isNotEmpty) return ArkRenewalStatus.delegated;
  final scheduled = {for (final round in rounds) ...round.inputVtxoIds};
  return vtxos.any(
        (v) =>
            v.renewalDueAt(tipHeight, arkRefreshBlocksBeforeExpiry) &&
            !scheduled.contains(v.id),
      )
      ? ArkRenewalStatus.due
      : ArkRenewalStatus.current;
}

/// Renewal reconciliation by round id: the round must be gone from the pending
/// rounds, every renewed VTXO spent, and a successful round movement recorded.
/// It failed once the wallet library recorded as failed the movement of these
/// VTXOs, as it does when the server pays them out at their expiry instead.
/// Anything less is not a proof.
ArkOperationStatus? scuttleRenewalOutcome({
  required String? reference,
  required List<String> actualIds,
  required List<scuttle.ScuttleRoundState> rounds,
  required List<scuttle.ScuttleVtxo> vtxos,
  required List<scuttle.ScuttleMovement> history,
}) {
  final id = reference == null ? null : int.tryParse(reference);
  if (id == null || actualIds.isEmpty) return null;
  if (rounds.any((round) => round.id == id)) return null;
  final own = history
      .where(
        (m) =>
            m.subsystem == 'bark.round' &&
            m.kind == 'refresh' &&
            actualIds.every(m.inputVtxoIds.contains),
      )
      .toList();
  if (own.isNotEmpty &&
      own.every((m) => m.status == scuttle.ScuttleMovementStatus.failed)) {
    return ArkOperationStatus.failed;
  }
  final states = {for (final v in vtxos) v.id: v.state};
  if (actualIds.every((v) => states[v] == scuttle.ScuttleVtxoState.spent) &&
      history.any(
        (m) =>
            m.subsystem == 'bark.round' &&
            m.kind == 'refresh' &&
            m.status == scuttle.ScuttleMovementStatus.successful,
      )) {
    return ArkOperationStatus.succeeded;
  }
  return null;
}

/// Refuses a Board whose VTXO, what is left of it after [fee], is under the server's [minimum], and names an amount that passes.
ArkValidationFailure? scuttleBoardBelowMinimum({
  required BigInt net,
  required BigInt fee,
  required BigInt? minimum,
}) => minimum == null || net >= minimum
    ? null
    // The fee of a slightly larger amount can round up by one.
    : ArkValidationFailure.belowMinimum(Sats(minimum + fee + BigInt.one));
