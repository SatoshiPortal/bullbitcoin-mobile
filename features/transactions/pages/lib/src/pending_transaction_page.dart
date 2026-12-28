import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Sats;

import 'transaction_date_format.dart';
import 'transaction_payment_text.dart';

/// Presentation data for a transaction's ordered, observed milestones.
BullPaymentProgress transactionPaymentProgress({
  required List<String> steps,
  required int completed,
  BullPaymentStepState currentState = BullPaymentStepState.active,
  int? sentStep,
  int? skippedAt,
  int? failedAt,
  BullPaymentRefund? refund,
}) => BullPaymentProgress(
  steps: steps,
  completed: completed,
  currentState: currentState,
  sentStep: sentStep,
  skippedAt: skippedAt,
  failedAt: failedAt,
  refund: refund,
);

final class TransactionPaymentStatusData {
  const TransactionPaymentStatusData({
    required this.network,
    required this.direction,
    required this.phase,
    required this.progress,
    required this.status,
    this.title,
    this.payjoin,
    this.route = const [],
    this.statusLine,
    this.explanation,
    this.amountSat,
    this.amountIsFunded = true,
    this.fiatEquivalent,
    this.fiatAmount,
    this.amountQualifier,
    this.refundCredit,
  });

  final BullPaymentNetwork network;
  final BullPaymentDirection direction;
  final BullPaymentPhase phase;
  final BullPaymentProgress progress;
  final TransactionPaymentText status;
  final TransactionPaymentText? title;
  final BullPayjoinTag? payjoin;

  /// The networks a swap goes through, source first.
  final List<BullPaymentNetwork> route;

  /// Where the payout of an order stands, under the headline.
  final TransactionPaymentText? statusLine;
  final TransactionPaymentText? explanation;
  final int? amountSat;

  /// False for a quoted amount nobody paid yet, which reads muted.
  final bool amountIsFunded;
  final String? fiatEquivalent;

  /// What an order is worth, shown big over its bitcoin.
  final ({num value, String currency})? fiatAmount;
  final TransactionPaymentText? amountQualifier;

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
    this.extraFooterHeight = 0,
  });

  final TransactionPaymentStatusData data;

  /// Null when leaving is refused: the close control then hides.
  final VoidCallback? onClose;
  final Widget? bottom;

  /// See [BullPaymentTransition.extraFooterHeight].
  final double extraFooterHeight;

  @override
  Widget build(BuildContext context) => BullPaymentTransition(
    network: data.network,
    direction: data.direction,
    title: data.title?.resolve(context),
    headerBuilder: (context, title) => PreferredSize(
      // The toolbar band alone: below the safe inset, with no progress strip to
      // reserve (the details chrome adds its own AppBar bottom instead), so the
      // Status and Details titles centre on the same line.
      preferredSize: Size.fromHeight(
        AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight,
      ),
      child: BullTopBar(title: title, onAction: onClose),
    ),
    phase: data.phase,
    progress: data.progress,
    status: data.status.resolve(context),
    statusTag: data.status.resolve(context),
    payjoin: data.payjoin,
    statusLine: switch (data.progress.refund) {
      BullPaymentRefund.available =>
        TransactionPaymentWord.refundInProgress.resolve(context),
      BullPaymentRefund.done => TransactionPaymentWord.refunded.resolve(
        context,
      ),
      null => data.statusLine?.resolve(context),
    },
    route: [
      for (final network in data.route)
        (network: network, name: transactionNetworkName(context, network)),
    ],
    explanation: data.explanation?.resolve(context),
    useStatusCaption: true,
    amount: switch (data.progress.refund) {
      BullPaymentRefund.done => switch (data.refundCredit) {
        final credit? => BullAmount.statusHero(
          magnitude: Sats.fromInt(credit.sats),
          sign: BullAmountSign.none,
          fiatEquivalent: credit.fiatEquivalent,
        ),
        null => null,
      },
      BullPaymentRefund.available => null,
      null => switch ((data.amountSat, data.fiatAmount)) {
        (final sats, final fiat?) => _FiatStatusAmount(
          fiat: fiat,
          sats: sats,
          muted: !data.amountIsFunded,
          qualifier: data.amountQualifier?.resolve(context),
        ),
        (final sats?, _) => BullAmount.statusHero(
          magnitude: Sats.fromInt(sats),
          sign: BullAmountSign.none,
          fiatEquivalent: data.fiatEquivalent,
          qualifier: data.amountQualifier?.resolve(context),
        ),
        _ => null,
      },
    },
    bottom: bottom,
    extraFooterHeight: extraFooterHeight,
    onDone: () {},
  );
}

class _FiatStatusAmount extends StatelessWidget {
  const _FiatStatusAmount({
    required this.fiat,
    required this.sats,
    required this.muted,
    required this.qualifier,
  });

  final ({num value, String currency}) fiat;
  final int? sats;
  final bool muted;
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
              ? bullFiatMagnitude(context, fiat.value, fiat.currency)
              : TransactionsLocalizations.of(context).amountHidden,
          unit: fiat.currency,
          fiat: switch (sats) {
            final sats? when visible => transactionBitcoinText(context, sats),
            _ => null,
          },
          muted: muted,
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
