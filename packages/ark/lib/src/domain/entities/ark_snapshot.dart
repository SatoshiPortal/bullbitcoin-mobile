import 'package:primitives/primitives.dart';

import 'ark_account.dart';
import 'ark_operation.dart';
import 'ark_quote.dart';

/// The server refreshes a VTXO this many blocks before it expires, about a day. The native wallet is opened with the same number.
const arkRefreshBlocksBeforeExpiry = 144;

enum ArkVtxoState { spendable, locked, spent, exited, unknown, abandonedBoard }

enum ArkRecoveryStatus { unknown, notRun, complete, incomplete, failed }

enum ArkRenewalStatus { unknown, current, due, delegated, failed }

enum ArkExitStatus {
  unknown,
  none,
  pending,
  claimable,
  submitted,
  claimed,
  failed,

  /// Spent in Ark before its exit completed.
  canceled,
}

enum ArkObligationStatus { unknown, none, present }

/// Whether enough of the co-signers the app trusts signed a refresh.
enum ArkCosignerVerdict {
  /// The server has not delivered the proof.
  awaiting,
  met,
  unmet,
  invalid,
}

/// What the server reports of the expiry payout of a VTXO.
enum ArkExpiryPayout {
  /// The server does not count its transaction as paid yet.
  pending,
  paid,

  /// The VTXO was worth no more than the payout fee, so the server pays nothing.
  forfeited,
}

final class ArkVtxo {
  final String id;
  final Sats amount;
  final int expiryHeight;
  final ArkVtxoState state;
  final String? anchor;
  final bool pendingRound;

  /// The server holds a refresh for this VTXO that is not late: nothing is left for its owner to do.
  final bool refreshScheduled;

  /// The server has not run the refresh scheduled for this VTXO, past the delay the wallet allows it.
  final bool refreshMissed;

  /// What the server reports of the expiry payout it settled this expired VTXO with; null when there is none.
  final ArkExpiryPayout? payout;

  /// When the expiry payout was made: the time of its block once seen on-chain, as worked out from the expiry height before that; null when nothing dates it yet.
  final DateTime? payoutAt;

  /// The transaction that made the expiry payout, once seen on-chain.
  final String? payoutTxid;

  /// What the wallet verified of the co-signers of the refresh that made this VTXO; null when there is nothing to verify.
  final ArkCosignerVerdict? cosigners;

  /// Weight units of the transactions an emergency exit of this VTXO alone has to broadcast; 0 when the wallet has not said.
  final int exitWeight;

  ArkVtxo({
    required this.id,
    required this.amount,
    required this.expiryHeight,
    required this.state,
    this.anchor,
    this.pendingRound = false,
    this.refreshScheduled = false,
    this.refreshMissed = false,
    this.payout,
    this.payoutAt,
    this.payoutTxid,
    this.cosigners,
    this.exitWeight = 0,
  }) {
    if (id.isEmpty || expiryHeight < 0 || exitWeight < 0) {
      throw ArgumentError('Invalid VTXO');
    }
  }

  ArkVtxo withRefreshScheduled(bool scheduled) => ArkVtxo(
    id: id,
    amount: amount,
    expiryHeight: expiryHeight,
    state: state,
    anchor: anchor,
    pendingRound: pendingRound,
    refreshScheduled: scheduled,
    refreshMissed: refreshMissed,
    payout: payout,
    payoutAt: payoutAt,
    payoutTxid: payoutTxid,
    cosigners: cosigners,
    exitWeight: exitWeight,
  );

  ArkVtxo withPayout(
    ArkExpiryPayout? payout, {
    required DateTime? at,
    required String? txid,
  }) => ArkVtxo(
    id: id,
    amount: amount,
    expiryHeight: expiryHeight,
    state: state,
    anchor: anchor,
    pendingRound: pendingRound,
    refreshScheduled: refreshScheduled,
    refreshMissed: refreshMissed,
    payout: payout,
    payoutAt: at,
    payoutTxid: txid,
    cosigners: cosigners,
    exitWeight: exitWeight,
  );

  /// Whether an emergency exit of this VTXO alone costs more than the VTXO is worth at [feeRate]: the wallet library's own rule, twice the fee of its exit transactions to cover the transactions that pay for them. Never when its weight is not known.
  bool uneconomicalToExit(FeeRate feeRate) =>
      exitWeight > 0 &&
      amount.value <
          BigInt.from((feeRate.satsPerVbyte * exitWeight / 2).ceil());

  /// The server settled this expired VTXO with an expiry payout.
  bool get expiryPayout => payout != null;

  /// Without enough co-signers, the operator alone could take this VTXO back while its owner was away.
  bool get cosignersUnconfirmed =>
      cosigners != null && cosigners != ArkCosignerVerdict.met;

  bool eligibleAt(int tipHeight) =>
      state == ArkVtxoState.spendable &&
      !pendingRound &&
      expiryHeight > tipHeight;
  bool renewalDueAt(int tipHeight, int threshold) =>
      eligibleAt(tipHeight) && expiryHeight - tipHeight < threshold;
}

typedef ArkConfirmations = ({int current, int required});

final class ArkMovement {
  final String id;
  final ArkMovementKind kind;
  final ArkMovementStatus status;

  /// Native movement direction; incoming does not prove an external sender.
  final ArkMovementDirection direction;
  final Sats? amount;

  /// An on-chain send reports the recipient principal in [amount].
  final bool isOnchainSend;

  /// True only when the native signed effective balance was positive.
  final bool positiveEffectiveAmount;
  final Sats? fee;

  /// What the bitcoin transaction that funded a Board paid, beside [fee].
  final Sats? networkFee;
  final DateTime? createdAt;
  final List<String> inputVtxoIds;
  final List<String> outputVtxoIds;
  final String? transactionId;

  /// Where the funds went, for a movement that sent them out of Ark.
  final List<String> sentTo;

  /// Where the funds arrived, for a movement that brought them into Ark.
  final List<String> receivedOn;

  /// When the movement settled; null while it is pending.
  final DateTime? completedAt;

  /// How far a Board's funding is from what the server asks; null for anything else, or when unknown.
  final ArkConfirmations? confirmations;

  /// The block the VTXO of an expiry payout expired at; null for anything else.
  final int? expiryHeight;

  /// The hash of a Lightning payment; null for anything else.
  final String? paymentHash;

  /// The preimage of a Lightning payment, once it settled.
  final String? paymentPreimage;
  ArkMovement({
    required this.id,
    required this.kind,
    required this.status,
    this.direction = ArkMovementDirection.unknown,
    this.amount,
    this.isOnchainSend = false,
    this.positiveEffectiveAmount = false,
    this.fee,
    this.networkFee,
    this.createdAt,
    List<String> inputVtxoIds = const [],
    List<String> outputVtxoIds = const [],
    this.transactionId,
    List<String> sentTo = const [],
    List<String> receivedOn = const [],
    this.completedAt,
    this.confirmations,
    this.expiryHeight,
    this.paymentHash,
    this.paymentPreimage,
  }) : inputVtxoIds = List.unmodifiable(inputVtxoIds),
       outputVtxoIds = List.unmodifiable(outputVtxoIds),
       sentTo = List.unmodifiable(sentTo),
       receivedOn = List.unmodifiable(receivedOn);

  ArkMovement _funded({String? address, ArkConfirmations? confirmations}) =>
      ArkMovement(
        id: id,
        kind: kind,
        status: status,
        direction: direction,
        amount: amount,
        isOnchainSend: isOnchainSend,
        positiveEffectiveAmount: positiveEffectiveAmount,
        fee: fee,
        networkFee: networkFee,
        createdAt: createdAt,
        inputVtxoIds: inputVtxoIds,
        outputVtxoIds: outputVtxoIds,
        transactionId: transactionId,
        sentTo: sentTo,
        receivedOn: address == null ? receivedOn : [address],
        completedAt: completedAt,
        confirmations: confirmations,
        expiryHeight: expiryHeight,
        paymentHash: paymentHash,
        paymentPreimage: paymentPreimage,
      );

  /// A Board that failed with nothing reaching Ark: its review was left
  /// before funding was signed, so no funds moved. An unknown amount, or any
  /// amount that did reach Ark, is never treated as unfunded.
  bool get isUnfundedBoard =>
      kind == ArkMovementKind.board &&
      status == ArkMovementStatus.failed &&
      amount?.value == BigInt.zero;

  /// What a Board took out of the Bitcoin wallet, with both its fees.
  Sats? get boardTotal {
    final (received, cost, network) = (amount, fee, networkFee);
    if (kind != ArkMovementKind.board ||
        isUnfundedBoard ||
        received == null ||
        cost == null ||
        network == null) {
      return null;
    }
    return Sats(received.value + cost.value + network.value);
  }

  /// Only a pending movement can show a quoted net alongside its fee.
  Sats? get pendingRecipientAmount {
    final principal = amount;
    final cost = fee;
    if (status != ArkMovementStatus.pending ||
        principal == null ||
        cost == null) {
      return null;
    }
    if (isOnchainSend) return principal;
    return cost.value <= principal.value
        ? Sats(principal.value - cost.value)
        : null;
  }
}

final class ArkServerInfo {
  final String publicKey;
  final int? roundIntervalSeconds;
  final int? vtxoLifetimeBlocks;
  final Sats? minimumBoard;
  final Sats? maximumVtxo;
  final int? boardConfirmations;
  const ArkServerInfo({
    required this.publicKey,
    this.roundIntervalSeconds,
    this.vtxoLifetimeBlocks,
    this.minimumBoard,
    this.maximumVtxo,
    this.boardConfirmations,
  });
}

/// Missing observations stay nullable; unknown obligations fail closed.
final class ArkSnapshot {
  final ArkAccountId account;
  final int revision;
  final DateTime observedAt;
  final int? tipHeight;
  final bool stale;
  final Sats? spendable;
  final Sats? pending;
  final Sats? confirmedReserve;
  final List<ArkVtxo> vtxos;
  final List<ArkMovement> movements;
  final List<ArkOperation> operations;
  final List<ArkExit> exitDetails;
  final List<ArkPendingBoard> pendingBoards;
  final ArkSectionCompleteness vtxoCompleteness;
  final ArkServerInfo? serverInfo;
  final ArkRenewalStatus renewal;
  final ArkExitStatus exits;
  final ArkRecoveryStatus recovery;
  final ArkObligationStatus obligations;

  /// Board-only pending balance after proved exclusions; null when unobserved.
  final Sats? pendingBoardBalance;
  final int? pendingBoardCount;
  final int? pendingLightningCount;
  final int? pendingRoundCount;
  final bool usingFallback;

  ArkSnapshot({
    required this.account,
    required this.revision,
    required this.observedAt,
    this.tipHeight,
    this.stale = true,
    this.spendable,
    this.pending,
    this.confirmedReserve,
    List<ArkVtxo> vtxos = const [],
    List<ArkMovement> movements = const [],
    List<ArkOperation> operations = const [],
    List<ArkExit> exitDetails = const [],
    List<ArkPendingBoard> pendingBoards = const [],
    this.vtxoCompleteness = ArkSectionCompleteness.unknown,
    this.serverInfo,
    this.renewal = ArkRenewalStatus.unknown,
    this.exits = ArkExitStatus.unknown,
    this.recovery = ArkRecoveryStatus.unknown,
    this.obligations = ArkObligationStatus.unknown,
    this.pendingBoardBalance,
    this.pendingBoardCount,
    this.pendingLightningCount,
    this.pendingRoundCount,
    this.usingFallback = false,
  }) : vtxos = List.unmodifiable(vtxos),
       movements = List.unmodifiable(movements),
       operations = List.unmodifiable(operations),
       exitDetails = List.unmodifiable(exitDetails),
       pendingBoards = List.unmodifiable(pendingBoards) {
    final height = tipHeight;
    if (revision < 0 || (height != null && height < 0)) {
      throw ArgumentError('Invalid snapshot revision or height');
    }
  }

  /// The history without the Boards whose review was left before funding was signed: no funds moved, and Bark keeps them pending until they near their expiry. With one entry for each VTXO the server settled with an expiry payout, placed where the VTXO expired.
  List<ArkMovement> get shownMovements {
    final abandoned = {
      for (final v in vtxos)
        if (v.state == ArkVtxoState.abandonedBoard) v.id,
    };
    final shown = [
      for (final m in movements)
        if (m.kind != ArkMovementKind.board ||
            m.outputVtxoIds.isEmpty ||
            !m.outputVtxoIds.every(abandoned.contains))
          _withFunding(m),
    ];
    _joinExits(shown);
    for (final payout in _expiryPayouts) {
      final at = payout.createdAt;
      final older = at == null
          ? -1
          : shown.indexWhere((m) => !(m.createdAt?.isAfter(at) ?? true));
      shown.insert(older < 0 ? shown.length : older, payout);
    }
    return shown;
  }

  /// Bark records one exit for each VTXO. Those started together are one exit, under the id of the operation that started it and as settled as its least settled VTXO.
  void _joinExits(List<ArkMovement> shown) {
    for (final operation in operations) {
      if (operation.kind != ArkOperationKind.emergencyExit) continue;
      final parts = [
        for (final m in shown)
          if (m.kind == ArkMovementKind.exit &&
              m.inputVtxoIds.any(operation.actualIds.contains))
            m,
      ];
      if (parts.length < 2) continue;
      // One spent before its exit completed left the exit.
      final kept = parts
          .where((m) => m.status != ArkMovementStatus.failed)
          .toList();
      Sats? sum(Sats? Function(ArkMovement) read) {
        final values = (kept.isEmpty ? parts : kept).map(read).toList();
        return values.contains(null)
            ? null
            : Sats(values.nonNulls.fold(BigInt.zero, (a, b) => a + b.value));
      }

      final at = shown.indexOf(parts.first);
      shown.removeWhere(parts.contains);
      shown.insert(
        at,
        ArkMovement(
          id: operation.id,
          kind: ArkMovementKind.exit,
          status: const [
            ArkMovementStatus.pending,
            ArkMovementStatus.unknown,
            ArkMovementStatus.successful,
            ArkMovementStatus.failed,
          ].firstWhere((status) => parts.any((m) => m.status == status)),
          direction: parts.first.direction,
          amount: sum((m) => m.amount),
          fee: sum((m) => m.fee),
          createdAt: parts.last.createdAt,
          completedAt: parts.any((m) => m.completedAt == null)
              ? null
              : parts.first.completedAt,
          inputVtxoIds: [for (final m in parts) ...m.inputVtxoIds],
        ),
      );
    }
  }

  /// Bark's history names the transaction of a Board but neither its address, which this phone kept with the operation, nor its confirmations.
  ArkMovement _withFunding(ArkMovement m) {
    final txid = m.transactionId;
    if (m.kind != ArkMovementKind.board || txid == null) return m;
    return m._funded(
      address: operations
          .where((operation) => operation.nativeReference == txid)
          .firstOrNull
          ?.boardFunding
          ?.address,
      confirmations: m.status == ArkMovementStatus.pending
          ? boardConfirmations(txid)
          : null,
    );
  }

  /// The wallet's record of the sent payment [operation], matched on the reference it was given: the record's id, or the payment hash over Lightning. An invoice tried again has one record per try; the last one counts.
  ArkMovement? paymentMovement(ArkOperation operation) {
    final reference = operation.nativeReference;
    if (reference == null || operation.kind != ArkOperationKind.payment) {
      return null;
    }
    return movements
        .where(
          (m) =>
              m.kind == ArkMovementKind.payment &&
              (m.id == reference || m.paymentHash == reference),
        )
        .fold<ArkMovement?>(
          null,
          (last, m) =>
              last == null ||
                  (int.tryParse(m.id) ?? 0) > (int.tryParse(last.id) ?? 0)
              ? m
              : last,
        );
  }

  /// The confirmations of the pending Board funded by [txid], out of those the server asks for.
  ArkConfirmations? boardConfirmations(String? txid) {
    final required = serverInfo?.boardConfirmations;
    final current = pendingBoards
        .where((board) => board.fundingTxid == txid)
        .firstOrNull
        ?.confirmations;
    if (required == null || required < 1 || current == null) return null;
    return (
      current: current < required ? current : required,
      required: required,
    );
  }

  Iterable<ArkMovement> get _expiryPayouts sync* {
    for (final v in vtxos) {
      final payout = v.payout;
      if (payout == null || v.state != ArkVtxoState.spent) continue;
      yield ArkMovement(
        id: 'expiry-payout:${v.id}',
        kind: ArkMovementKind.expiryPayout,
        status: switch (payout) {
          ArkExpiryPayout.pending => ArkMovementStatus.pending,
          ArkExpiryPayout.paid => ArkMovementStatus.successful,
          ArkExpiryPayout.forfeited => ArkMovementStatus.failed,
        },
        direction: ArkMovementDirection.outgoing,
        amount: v.amount,
        createdAt: _notBeforeArrival(v),
        completedAt: payout == ArkExpiryPayout.paid && v.payoutTxid != null
            ? _notBeforeArrival(v)
            : null,
        transactionId: v.payoutTxid,
        expiryHeight: v.expiryHeight,
        inputVtxoIds: [v.id],
      );
    }
  }

  /// [ArkVtxo.payoutAt] is worked out from block heights: blocks faster than usual would put it before the VTXO was received.
  DateTime? _notBeforeArrival(ArkVtxo vtxo) {
    final at = vtxo.payoutAt;
    if (at == null) return null;
    for (final m in movements) {
      if (!m.outputVtxoIds.contains(vtxo.id)) continue;
      final arrival = m.completedAt ?? m.createdAt;
      if (arrival != null && arrival.isAfter(at)) return arrival;
    }
    return at;
  }

  bool get vtxoInventoryComplete =>
      vtxoCompleteness == ArkSectionCompleteness.complete;

  /// Whether one of [ids] has an exit under way that spending it would end.
  bool isExiting(List<String> ids) => exitDetails.any(
    (exit) => exit.status == ArkExitStatus.pending && ids.contains(exit.id),
  );

  /// Safe for disabling/new-route policy; never safe for deleting custody.
  bool get hasFundsOrObligations =>
      stale ||
      !vtxoInventoryComplete ||
      obligations != ArkObligationStatus.none ||
      recovery != ArkRecoveryStatus.complete ||
      [
        spendable,
        pending,
        confirmedReserve,
      ].any((value) => value == null || value.value > BigInt.zero) ||
      vtxos.any(
        (v) => v.state != ArkVtxoState.spent && v.state != ArkVtxoState.exited,
      ) ||
      exits != ArkExitStatus.none ||
      operations.any(
        (operation) =>
            operation.status != ArkOperationStatus.succeeded &&
            operation.status != ArkOperationStatus.failed,
      ) ||
      [
        pendingBoardCount,
        pendingLightningCount,
        pendingRoundCount,
      ].any((count) => count == null || count > 0);
}

final class ArkPassOutcome {
  final ArkSnapshot snapshot;
  final List<String> failedStages;
  final List<String> submittedRounds;
  final Set<ArkStage> completedStages;
  final Set<ArkStage> failedStageKinds;
  ArkPassOutcome({
    required this.snapshot,
    List<String> failedStages = const [],
    List<String> submittedRounds = const [],
    Set<ArkStage> completedStages = const {},
    Set<ArkStage> failedStageKinds = const {},
  }) : failedStages = List.unmodifiable(failedStages),
       submittedRounds = List.unmodifiable(submittedRounds),
       completedStages = Set.unmodifiable(completedStages),
       failedStageKinds = Set.unmodifiable(failedStageKinds);
}

/// Section evidence is independent of whether a cached balance exists.
enum ArkStage {
  ark,
  lightning,
  rounds,
  boards,
  server,
  onchain,
  vtxos,
  exits,
  renewal,
}

enum ArkSectionCompleteness { unknown, complete, incomplete }

enum ArkExitTransactionStatus { waiting, broadcast, confirmed }

/// One bitcoin transaction an exit needs confirmed.
final class ArkExitTransaction {
  final String txid;
  final ArkExitTransactionStatus status;
  const ArkExitTransaction({required this.txid, required this.status});
}

final class ArkExit {
  final String id;
  final Sats amount;
  final ArkExitStatus status;
  final int? claimableHeight;
  final String? claimTxid;

  /// Blocks to wait once the last of [transactions] confirms.
  final int? delayBlocks;

  /// In the order they confirm. Empty when the wallet did not report them.
  final List<ArkExitTransaction> transactions;
  const ArkExit({
    required this.id,
    required this.amount,
    required this.status,
    this.claimableHeight,
    this.claimTxid,
    this.delayBlocks,
    this.transactions = const [],
  });
}

final class ArkPendingBoard {
  final String vtxoId;
  final String fundingTxid;
  final Sats amount;
  final int? expiryHeight;

  /// Confirmations of the funding, when they could be read.
  final int? confirmations;
  const ArkPendingBoard({
    required this.vtxoId,
    required this.fundingTxid,
    required this.amount,
    this.expiryHeight,
    this.confirmations,
  });
}

enum ArkMovementKind {
  board,
  payment,
  renewal,
  exit,
  lightningReceive,

  /// A VTXO the server settled with an expiry payout. The wallet records no movement for one.
  expiryPayout,
  unknown,
}

enum ArkMovementStatus { pending, successful, failed, unknown }

enum ArkMovementDirection { incoming, outgoing, unknown }
