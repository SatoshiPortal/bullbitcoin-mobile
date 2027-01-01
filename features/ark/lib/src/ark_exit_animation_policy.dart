import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';

BullPaymentPhase? arkExitAnimationPhase(ArkExitStatus status) =>
    switch (status) {
      // Nothing is left to follow once the VTXO is spent in Ark.
      ArkExitStatus.unknown ||
      ArkExitStatus.none ||
      ArkExitStatus.canceled => null,
      ArkExitStatus.failed => BullPaymentPhase.failed,
      ArkExitStatus.claimed => BullPaymentPhase.success,
      _ => BullPaymentPhase.sending,
    };

/// The four stages the exit scene draws: started, exit transactions, exit delay, claim. [steps] holds their labels in that order.
///
/// Bark knows the claimable height only once every exit transaction has confirmed, so a pending exit with one is in its delay. A failed exit stops at the first stage it never finished, deduced from what the exit still carries.
BullPaymentProgress? arkExitAnimationProgress(
  ArkExit exit, {
  required List<String> steps,
  int? delayBlocksLeft,
}) {
  assert(steps.length == 4);
  final unrolled = exit.claimableHeight != null;
  switch (exit.status) {
    case ArkExitStatus.unknown || ArkExitStatus.none || ArkExitStatus.canceled:
      return null;
    case ArkExitStatus.failed:
      final failed = (exit.claimTxid?.isNotEmpty ?? false)
          ? 3
          : unrolled
          ? 2
          : 1;
      return BullPaymentProgress(
        steps: steps,
        completed: failed,
        failedAt: failed,
      );
    case ArkExitStatus.pending when !unrolled:
      final total = exit.transactions.length;
      return BullPaymentProgress(
        steps: steps,
        completed: 1,
        currentFraction: total == 0
            ? null
            : arkExitConfirmedTransactions(exit) / total,
      );
    case ArkExitStatus.pending:
      final delay = exit.delayBlocks;
      return BullPaymentProgress(
        steps: steps,
        completed: 2,
        currentFraction: delay == null || delay <= 0 || delayBlocksLeft == null
            ? null
            : (1 - delayBlocksLeft / delay).clamp(0, 1).toDouble(),
      );
    case ArkExitStatus.claimable:
      return BullPaymentProgress(steps: steps, completed: 3);
    case ArkExitStatus.submitted:
      return BullPaymentProgress(
        steps: steps,
        completed: 3,
        currentState: BullPaymentStepState.broadcast,
      );
    case ArkExitStatus.claimed:
      return BullPaymentProgress(steps: steps, completed: 4);
  }
}

int arkExitConfirmedTransactions(ArkExit exit) => exit.transactions
    .where((t) => t.status == ArkExitTransactionStatus.confirmed)
    .length;
