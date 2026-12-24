import 'package:bull_ui/bull_ui.dart';
import 'package:silent_pages/silent_pages.dart'
    show
        SpTransactionDirectionDisplay,
        SpTransactionPage,
        SpTransactionStatusDisplay;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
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
    final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
    final hidden =
        snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
    final sats = payment.amountSat.value.toInt();
    final share = shareIdentifier;
    final identifier = payment.txid;
    final network = payment.network;
    final hasExplorer =
        network != null &&
        NetworkCapabilities.supports(network, NetworkCapability.publicExplorer);
    void showFailure() {
      if (context.mounted) {
        BullSnackBar.show(context, message: loc.oopsSomethingWentWrong);
      }
    }

    return SpTransactionPage(
      direction: switch (payment.direction) {
        SpPaymentDirection.receive => SpTransactionDirectionDisplay.receive,
        SpPaymentDirection.send => SpTransactionDirectionDisplay.send,
        SpPaymentDirection.selfSend => SpTransactionDirectionDisplay.selfSend,
      },
      status: switch (payment.status) {
        SpPaymentStatus.unconfirmed => SpTransactionStatusDisplay.unconfirmed,
        SpPaymentStatus.confirmedUnverified =>
          SpTransactionStatusDisplay.confirmedUnverified,
        SpPaymentStatus.verified => SpTransactionStatusDisplay.verified,
        SpPaymentStatus.verifyFailed => SpTransactionStatusDisplay.verifyFailed,
      },
      amountSat: sats,
      hideAmounts: hidden,
      fiat: hidden ? null : watchFiat?.call(context, sats),
      timestamp: payment.timestamp == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (payment.timestamp ?? BigInt.zero).toInt() * 1000,
            ),
      txId: identifier,
      blockHeight: payment.height,
      feeSat: payment.feeSat?.value.toInt(),
      onExplorer: hasExplorer
          ? () async {
              try {
                final result = await context.read<MempoolLinks>().transaction(
                  identifier,
                  network: network,
                );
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
      onShare: share == null
          ? null
          : () async {
              if (await share(context, identifier) case Err()) {
                showFailure();
              }
            },
      onOpenValidation: () =>
          context.pushNamed(SpRoute.spHeaderValidation.name),
      showBackButton: true,
      onClose: () => context.pop(),
    );
  }
}
