import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';

/// Statuses of an Ark operation as Scuttle exposes them: created `pending`,
/// then completed: the first and last of [steps]. A Board also waits for
/// confirmations in between, its [pendingStep] once they are known.
/// [pendingState] is how the pending status reads: a Board's funding
/// transaction is already on the network while it is pending.
///
/// An unknown outcome is held at the first status, never failed.
BullPaymentProgress arkPaymentProgress(
  ArkOperationStatus? status, {
  required List<String> steps,
  BullPaymentStepState pendingState = BullPaymentStepState.active,
  int pendingStep = 0,
}) {
  final last = steps.length - 1;
  return switch (status) {
    ArkOperationStatus.succeeded => BullPaymentProgress(
      steps: steps,
      completed: last,
    ),
    ArkOperationStatus.failed || ArkOperationStatus.conflicted =>
      BullPaymentProgress(steps: steps, completed: last, failedAt: last),
    ArkOperationStatus.outcomeUnknown => BullPaymentProgress(
      steps: steps,
      completed: 0,
      currentState: BullPaymentStepState.held,
    ),
    ArkOperationStatus.pending => BullPaymentProgress(
      steps: steps,
      completed: pendingStep,
      currentState: pendingState,
    ),
    _ => BullPaymentProgress(steps: steps, completed: 0),
  };
}
