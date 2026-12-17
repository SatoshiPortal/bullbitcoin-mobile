import 'package:bull_ui/bull_ui.dart'
    show BullTransactionListItemData, bullTimeAgo;
import 'package:bull_ui/pages.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/sp_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// Resolves an [SpPayment] into display data for the shared transaction row.
BullTransactionListItemData spPaymentListItemData(
  BuildContext context,
  SpPayment payment,
) {
  final isIncoming = payment.direction == SpPaymentDirection.receive;
  final isSp = payment.hasSpOutput;

  return spActivityItemData(
    context,
    incoming: isIncoming,
    signedSats: payment.amountSat.value.toInt(),
    isSilentPayment: isSp,
    networkLabel: isSp
        ? context.silentLoc.silentCoinSourceSp
        : context.silentLoc.silentReceiveTabTaproot.toUpperCase(),
    status: SpPaymentStatusLabel(payment: payment),
    onTap: () =>
        context.pushNamed(SpRoute.spTransactionDetails.name, extra: payment),
  );
}

/// Status line for one Silent Payments history entry. Tapping an unverified or
/// failed entry opens the header validation screen that explains why.
class SpPaymentStatusLabel extends StatelessWidget {
  const SpPaymentStatusLabel({required this.payment, super.key});

  final SpPayment payment;

  @override
  Widget build(BuildContext context) {
    final clickable =
        payment.status == SpPaymentStatus.confirmedUnverified ||
        payment.status == SpPaymentStatus.verifyFailed;
    final timestamp = payment.timestamp;
    final date = timestamp != null
        ? bullTimeAgo(
            context,
            DateTime.fromMillisecondsSinceEpoch(timestamp.toInt() * 1000),
          )
        : null;
    final label = switch (payment.status) {
      SpPaymentStatus.unconfirmed => context.silentLoc.transactionStatusPending,
      SpPaymentStatus.confirmedUnverified =>
        date != null
            ? '$date (${context.silentLoc.silentVerifying})'
            : context.silentLoc.silentVerifying,
      SpPaymentStatus.verified => date ?? context.silentLoc.silentConfirmed,
      SpPaymentStatus.verifyFailed =>
        context.silentLoc.silentVerificationFailed,
    };
    return SpActivityStatus(
      label: label,
      failed: payment.status == SpPaymentStatus.verifyFailed,
      showConfirmedIcon:
          payment.status == SpPaymentStatus.verified && date != null,
      onOpenValidation: clickable
          ? () => context.pushNamed(SpRoute.spHeaderValidation.name)
          : null,
    );
  }
}
