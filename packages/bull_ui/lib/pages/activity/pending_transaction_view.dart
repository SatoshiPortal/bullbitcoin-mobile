import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

final class TransactionPaymentStatusData {
  const TransactionPaymentStatusData({
    required this.network,
    required this.direction,
    required this.phase,
    required this.progress,
    required this.status,
    this.title,
    this.fallbackChipLabel,
    this.explanation,
    this.amountSat,
  });

  final BullPaymentNetwork network;
  final BullPaymentDirection direction;
  final BullPaymentPhase phase;
  final BullPaymentProgress progress;
  final String status;
  final String? title;
  final String? fallbackChipLabel;
  final String? explanation;
  final int? amountSat;
}

/// The Status tab, from the observations already projected for the scene.
class TransactionPaymentStatusView extends StatelessWidget {
  const TransactionPaymentStatusView({
    super.key,
    required this.data,
    required this.onClose,
    this.bottom,
  });

  final TransactionPaymentStatusData data;

  /// Null when leaving is refused: the close control then hides.
  final VoidCallback? onClose;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => BullPaymentTransition(
    network: data.network,
    direction: data.direction,
    title: data.title,
    headerBuilder: (context, title) => PreferredSize(
      preferredSize: Size.fromHeight(
        (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight) + 3,
      ),
      child: BullTopBar(title: title, onAction: onClose),
    ),
    phase: data.phase,
    progress: data.progress,
    status: data.status,
    statusTag: data.status,
    fallbackChipLabel: data.fallbackChipLabel,
    explanation: data.explanation,
    amount: switch ((data.amountSat, data.progress.refund)) {
      (final sats?, null) => BullAmount.signedSats(sats, interactive: false),
      _ => null,
    },
    bottom: bottom,
    onDone: () {},
  );
}

final class PendingTransactionData {
  const PendingTransactionData({
    required this.title,
    this.waitExpiredMessage,
    this.working = false,
  });

  final String title;
  final String? waitExpiredMessage;
  final bool working;
}

/// The Details tab while waiting for a broadcast to appear in the wallet.
///
/// The route owns tab selection, sync, back policy and reviewed facts.
class PendingTransactionView extends StatelessWidget {
  const PendingTransactionView({
    super.key,
    required this.data,
    required this.onClose,
    required this.status,
    required this.amount,
    required this.details,
    this.onRefresh,
    this.onRetry,
    this.retryLabel,
  });

  final PendingTransactionData data;

  /// Null when leaving is refused: the close control then hides.
  final VoidCallback? onClose;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onRetry;
  final String? retryLabel;
  final Widget status;
  final Widget amount;
  final Widget details;

  @override
  Widget build(BuildContext context) => BullTransactionDetailsPage(
    title: data.title,
    isLoading: false,
    isIncoming: false,
    handlesBack: false,
    onClose: onClose,
    onRefresh: onRefresh,
    appBarBottom: PreferredSize(
      preferredSize: const Size.fromHeight(3),
      child: BullFadingLinearProgress(
        trigger: data.working,
        backgroundColor: context.bull.onPrimary,
        foregroundColor: context.bull.primary,
      ),
    ),
    status: status,
    amount: amount,
    beforeDetails: [
      if ((data.waitExpiredMessage, retryLabel, onRetry) case (
        final message?,
        final label?,
        final retry?,
      )) ...[
        Text(message, textAlign: TextAlign.center),
        const Gap(16),
        BullButton.secondary(label: label, onPressed: retry),
        const Gap(16),
      ],
    ],
    details: details,
    // A note belongs to a transaction: none until the wallet has it.
    footer: const [SizedBox.shrink(), Gap(16)],
  );
}
