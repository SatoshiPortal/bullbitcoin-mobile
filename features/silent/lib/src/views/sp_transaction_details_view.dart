import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/entities/sp_payment.dart';
import '../presentation/silent_l10n.dart';
import '../sp_router.dart';

class SpTransactionDetailsView extends StatelessWidget {
  final SpPayment payment;
  final BullShareIdentifier? shareIdentifier;
  final String? Function(BuildContext, int)? watchFiat;

  const SpTransactionDetailsView({
    super.key,
    required this.payment,
    this.shareIdentifier,
    this.watchFiat,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.silentLoc;
    final status = payment.status;
    final incoming = payment.direction == SpPaymentDirection.receive;
    final confirmed = status == SpPaymentStatus.verified;
    final clickable =
        status == SpPaymentStatus.confirmedUnverified ||
        status == SpPaymentStatus.verifyFailed;
    final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
    final hidden =
        snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
    final sats = payment.amountSat.value.toInt();
    final locale = bullDateLocale(context);
    final amount = hidden
        ? BullUiLocalizations.of(context).amountHidden
        : NumberFormat.decimalPattern(locale).format(sats);
    final share = shareIdentifier;
    final identifier = payment.txid;
    final network = payment.network;
    final hasExplorer =
        network != null &&
        NetworkCapabilities.supports(network, NetworkCapability.publicExplorer);
    final shortened = bullShortIdentifier(identifier);
    void showFailure() {
      if (context.mounted) {
        BullSnackBar.show(context, message: loc.oopsSomethingWentWrong);
      }
    }

    return SpTransactionPage(
      title: payment.direction == SpPaymentDirection.selfSend
          ? loc.silentSelfSend
          : confirmed
          ? incoming
                ? loc.silentReceived
                : loc.silentSent
          : incoming
          ? loc.silentIncomingPayment
          : loc.silentTransactionTitle,
      isIncoming: incoming,
      onClose: () => context.pop(),
      showBackButton: true,
      onOpenValidation: clickable
          ? () => context.pushNamed(SpRoute.spHeaderValidation.name)
          : null,
      isVerificationFailed: status == SpPaymentStatus.verifyFailed,
      statusLabel: loc.silentTransactionStatus,
      status: switch (status) {
        SpPaymentStatus.unconfirmed => loc.silentUnconfirmed,
        SpPaymentStatus.confirmedUnverified => loc.silentVerifying,
        SpPaymentStatus.verified => loc.silentConfirmed,
        SpPaymentStatus.verifyFailed => loc.silentVerificationFailed,
      },
      amount: amount,
      unit: BitcoinUnit.sats.code.toUpperCase(),
      fiat: hidden ? null : watchFiat?.call(context, sats),
      hideSign: hidden || payment.direction == SpPaymentDirection.selfSend,
      topRows: [
        if (payment.timestamp case final timestamp?)
          BullDetailsTableItem(
            label: loc.silentTransactionDateLabel,
            displayValue: DateFormat.yMMMd(locale).add_jm().format(
              DateTime.fromMillisecondsSinceEpoch(timestamp.toInt() * 1000),
            ),
            mutedLabel: true,
          ),
      ],
      rows: [
        BullDetailsTableItem(
          label: loc.silentNetworkLabel,
          displayValue: loc.silentNetworkName,
          mutedLabel: true,
          singleLineLabel: true,
        ),
        if (payment.height case final height?)
          BullDetailsTableItem(
            label: loc.silentBlockRowLabel,
            displayValue: '$height',
            mutedLabel: true,
            singleLineLabel: true,
          ),
        if (payment.feeSat case final fee? when fee.value > BigInt.zero)
          BullDetailsTableItem(
            label: loc.silentFeeLabel,
            mutedLabel: true,
            displayWidget: _fee(context, fee, hidden),
          ),
      ],
      transactionIdLabel: loc.silentTransactionIdLabel,
      transactionId: BullTextLink(
        text: shortened,
        textAlign: TextAlign.end,
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: BullIdentifierSheet(
            title: loc.silentTransactionIdLabel,
            value: identifier,
            copyLabel: loc.copyDialogButton,
            copiedMessage: loc.copiedToClipboard,
            splitTransactionId: true,
            explorerLabel: hasExplorer ? loc.viewerViewInExplorer : null,
            onExplorer: hasExplorer
                ? () async {
                    try {
                      final result = await context
                          .read<MempoolLinks>()
                          .transaction(identifier, network: network);
                      if (result case Ok(:final value)) {
                        if (await launchUrl(
                          value,
                          mode: LaunchMode.externalApplication,
                        )) {
                          return;
                        }
                      }
                    } on Exception {
                      // The platform error can include the identifier.
                    }
                    showFailure();
                  }
                : null,
            shareLabel: share == null ? null : loc.silentShare,
            onShare: share == null
                ? null
                : () async {
                    if (await share(context, identifier) case Err()) {
                      showFailure();
                    }
                  },
          ),
        ),
      ),
    );
  }

  Widget _fee(BuildContext context, Sats fee, bool hidden) {
    final label = context.silentLoc.silentFeeLabel;
    final value = hidden
        ? BullUiLocalizations.of(context).amountHidden
        : bullSignedAmount(
            FormatAmount.sats(fee.value.toInt()),
            BullAmountSign.debit,
          );
    return BullTextLink(
      text: value,
      textAlign: TextAlign.end,
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: label,
          rows: const [],
          total: BullFeeLine(label: label, value: value),
          explanation: '',
        ),
      ),
    );
  }
}
