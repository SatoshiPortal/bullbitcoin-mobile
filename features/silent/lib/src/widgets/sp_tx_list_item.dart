import 'package:bull_ui/bull_ui.dart' show bullTimeAgo, bullTimeOfDay;
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/sp_router.dart';

/// Resolves the SP payment and its verification action independently of
/// the transaction detail action.
Widget spPaymentListItem(BuildContext context, SpPayment payment) {
  final loc = context.silentLoc;
  final (title, direction) = switch (payment.direction) {
    SpPaymentDirection.receive => (
      loc.silentReceived,
      TransactionHistoryDirection.incoming,
    ),
    SpPaymentDirection.send => (
      loc.silentSent,
      TransactionHistoryDirection.outgoing,
    ),
    SpPaymentDirection.selfSend => (
      loc.silentSelfSend,
      TransactionHistoryDirection.transfer,
    ),
  };
  final failed = payment.status == SpPaymentStatus.verifyFailed;
  final canInspectValidation =
      failed || payment.status == SpPaymentStatus.confirmedUnverified;
  return spActivityItem(
    context,
    id: payment.txid,
    title: title,
    provenance: payment.hasSpOutput
        ? loc.silentPaymentSourceSp
        : loc.silentPaymentSourceTaproot,
    direction: direction,
    sats: payment.amountSat.value.toInt(),
    status: spPaymentRowStatus(context, payment),
    onOpenValidation: canInspectValidation
        ? () => context.pushNamed(SpRoute.spHeaderValidation.name)
        : null,
    onTap: () =>
        context.pushNamed(SpRoute.spTransactionDetails.name, extra: payment),
  );
}

TransactionHistoryStatusData spPaymentRowStatus(
  BuildContext context,
  SpPayment payment,
) {
  final loc = context.silentLoc;
  final timestamp = payment.timestamp;
  final time = timestamp == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(timestamp.toInt() * 1000);
  final label = switch (payment.status) {
    SpPaymentStatus.unconfirmed => loc.transactionStatusPending,
    SpPaymentStatus.confirmedUnverified =>
      time != null
          ? '${bullTimeAgo(context, time)} (${loc.silentVerifying})'
          : loc.silentVerifying,
    SpPaymentStatus.verified =>
      time == null ? loc.silentConfirmed : bullTimeOfDay(context, time),
    SpPaymentStatus.verifyFailed => loc.silentVerificationFailed,
  };
  return TransactionHistoryStatusData(
    label,
    isFailed: payment.status == SpPaymentStatus.verifyFailed,
    stateLabel: payment.status == SpPaymentStatus.verified && time != null
        ? loc.silentConfirmed
        : null,
  );
}
