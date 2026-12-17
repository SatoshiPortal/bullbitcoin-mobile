import 'package:bull_ui/bull_ui.dart' show bullTimeAgo;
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
  final incoming = payment.direction == SpPaymentDirection.receive;
  final failed = payment.status == SpPaymentStatus.verifyFailed;
  final canInspectValidation =
      failed || payment.status == SpPaymentStatus.confirmedUnverified;
  return spActivityItem(
    context,
    id: payment.txid,
    title: incoming ? loc.silentReceived : loc.silentSent,
    incoming: incoming,
    sats: payment.amountSat.value.toInt(),
    status: spPaymentRowStatus(context, payment),
    failed: failed,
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
      time == null
          ? loc.silentConfirmed
          : MaterialLocalizations.of(context)
                .formatTimeOfDay(TimeOfDay.fromDateTime(time)),
    SpPaymentStatus.verifyFailed => loc.silentVerificationFailed,
  };
  return TransactionHistoryStatusData(
    label,
    stateLabel: payment.status == SpPaymentStatus.verified && time != null
        ? loc.silentConfirmed
        : null,
  );
}
