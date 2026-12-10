import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullDetailsTableItem, BullTransactionViewer;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:url_launcher/url_launcher.dart';

class SpTransactionDetailsScreen extends StatelessWidget {
  const SpTransactionDetailsScreen({super.key, required this.payment});

  final SpPayment payment;

  @override
  Widget build(BuildContext context) {
    final loc = context.silentLoc;
    final status = payment.status;
    final clickable =
        status == SpPaymentStatus.confirmedUnverified ||
        status == SpPaymentStatus.verifyFailed;
    final amount = FormatAmount.sats(payment.amountSat.value.toInt());
    return SpTransactionPage(
      title: loc.silentTransactionTitle,
      isIncoming: payment.direction == SpPaymentDirection.receive,
      onClose: () => context.pop(),
      onOpenValidation: clickable
          ? () => context.pushNamed(SpRoute.spHeaderValidation.name)
          : null,
      isVerificationFailed: status == SpPaymentStatus.verifyFailed,
      status: switch (status) {
        SpPaymentStatus.unconfirmed => loc.silentUnconfirmed,
        SpPaymentStatus.confirmedUnverified => loc.silentVerifying,
        SpPaymentStatus.verified => loc.silentConfirmed,
        SpPaymentStatus.verifyFailed => loc.silentVerificationFailed,
      },
      amount: amount,
      rows: [
        BullDetailsTableItem(
          label: loc.silentDirectionLabel,
          displayValue: switch (payment.direction) {
            SpPaymentDirection.receive => loc.silentReceived,
            SpPaymentDirection.send => loc.silentSent,
            SpPaymentDirection.selfSend => loc.silentSelfSend,
          },
        ),
        BullDetailsTableItem(label: loc.amountLabel, displayValue: amount),
        if (payment.feeSat case final fee?)
          BullDetailsTableItem(
            label: loc.silentFeeLabel,
            displayValue: FormatAmount.sats(fee.value.toInt()),
          ),
        if (payment.height case final height?)
          BullDetailsTableItem(
            label: loc.silentBlockRowLabel,
            displayValue: '$height',
          ),
        if (payment.timestamp case final timestamp?)
          BullDetailsTableItem(
            label: loc.silentTransactionDateLabel,
            displayValue: DateFormat('MMM d, y, h:mm a').format(
              DateTime.fromMillisecondsSinceEpoch(timestamp.toInt() * 1000),
            ),
          ),
      ],
      transactionIdLabel: loc.silentTransactionIdLabel,
      transactionId: switch (payment.network) {
        final BitcoinNetwork network
            when network == BitcoinNetwork.mainnet ||
                network == BitcoinNetwork.testnet =>
          BullTransactionViewer(
            payment.txid,
            title: loc.transactionViewerTitle,
            copiedMessage: loc.copiedToClipboard,
            copyLabel: loc.viewerTapToCopy,
            explorerActions: [
              (
                copyLabel: loc.viewerCopyLink,
                openLabel: loc.viewerViewInExplorer,
                resolveUrl: () async {
                  final link = await context.read<MempoolLinks>().transaction(
                    payment.txid,
                    network: network,
                  );
                  return link.fold((uri) => uri.toString(), (_) => null);
                },
              ),
            ],
            openUrl: (url) async {
              await launchUrl(url, mode: LaunchMode.externalApplication);
            },
          ),
        _ => SelectableText(payment.txid),
      },
    );
  }
}
