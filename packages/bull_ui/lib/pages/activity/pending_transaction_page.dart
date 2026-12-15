import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Sats;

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
    this.amountSign,
    this.fiatEquivalent,
    this.fiatAmount,
    this.amountQualifier,
    this.refundCredit,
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
  final BullAmountSign? amountSign;
  final String? fiatEquivalent;
  final String? fiatAmount;
  final String? amountQualifier;

  /// A refund's own amount, independent of the original payment amount.
  final ({int sats, String? fiatEquivalent})? refundCredit;
}

/// The Status tab, from the observations already projected for the scene.
class TransactionPaymentStatus extends StatelessWidget {
  const TransactionPaymentStatus({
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
    useStatusCaption: true,
    amount: switch (data.progress.refund) {
      BullPaymentRefund.done => switch (data.refundCredit) {
        final credit? => BullAmount.statusHero(
          magnitude: Sats.fromInt(credit.sats),
          sign: BullAmountSign.credit,
          fiatEquivalent: credit.fiatEquivalent,
        ),
        null => null,
      },
      BullPaymentRefund.available => null,
      null => switch ((data.amountSat, data.fiatAmount)) {
        (final sats?, _) => BullAmount.statusHero(
          magnitude: Sats.fromInt(sats),
          sign: _sign,
          fiatEquivalent: data.fiatEquivalent,
          qualifier: data.amountQualifier,
        ),
        (_, final fiat?) => _FiatStatusAmount(
          value: fiat,
          sign: _sign,
          qualifier: data.amountQualifier,
        ),
        _ => null,
      },
    },
    bottom: bottom,
    onDone: () {},
  );

  BullAmountSign get _sign =>
      data.amountSign ??
      (data.direction == BullPaymentDirection.incoming
          ? BullAmountSign.credit
          : BullAmountSign.debit);
}

class _FiatStatusAmount extends StatelessWidget {
  const _FiatStatusAmount({
    required this.value,
    required this.sign,
    required this.qualifier,
  });

  final String value;
  final BullAmountSign sign;
  final String? qualifier;

  @override
  Widget build(BuildContext context) {
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    final visible =
        preferences != null && preferences.isReady && !preferences.hideAmounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        BullAmountHero(
          compact: true,
          amount: visible
              ? value
              : BullUiLocalizations.of(context).amountHidden,
          unit: null,
          sign: visible ? sign : BullAmountSign.none,
          muted: sign == BullAmountSign.none,
        ),
        if (qualifier case final note?)
          Text(
            note,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
      ],
    );
  }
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
class PendingTransactionPage extends StatelessWidget {
  const PendingTransactionPage({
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
