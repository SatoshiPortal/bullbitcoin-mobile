import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart';

import '../../review_presentation.dart';
import '../../send_localizations.dart';
import '../domain/reviewable_transaction.dart';

final class SignedReview {
  final BuildContext context;
  final ReviewableTransaction transaction;
  final ReviewMoney money;

  SignedReview(this.context, this.transaction) : money = ReviewMoney(context);

  BroadcastReviewHeroData hero({String? fiat}) {
    final paid = transaction.sendAmountSat;
    final scope = BullAmountScope.maybeOf(context);
    final unit = scope?.snapshot.unit ?? BitcoinUnit.sats;
    final l10n = BullUiLocalizations.of(context);
    return (
      amount: money.magnitude(paid ?? transaction.totalOutputsSat, unit),
      unit: unit.code.toUpperCase(),
      unitTooltip: unit == BitcoinUnit.btc
          ? l10n.amountSwitchToSats
          : l10n.amountSwitchToBtc,
      onUnitTap: scope == null || !scope.snapshot.isReady
          ? null
          : () => scope.changeDefaultUnit(unit),
      sign: money.hidden || paid == null
          ? BullAmountSign.none
          : BullAmountSign.debit,
      fiat: money.hidden ? null : fiat,
      status: paid == null ? context.loc.sendReviewTotalOutputs : null,
    );
  }

  List<Widget> rows({String? fromLabel, String? toLabel}) {
    final loc = context.loc;
    final tx = transaction;
    final fee = tx.feeSat;
    final paid = tx.sendAmountSat;
    final outputs = tx.recipientOutputs;
    final details = [
      reviewIdentifier(
        context,
        label: loc.transactionDetailLabelTransactionId,
        value: tx.txid,
        kind: ReviewIdentifierKind.transactionId,
      ),
      if (fromLabel != null)
        reviewText(loc.coreScreensFromLabel, fromLabel)
      else if (tx.resolvedInputs.isEmpty)
        reviewText(loc.coreScreensFromLabel, loc.coreScreensUnknown)
      else
        for (final (i, input) in tx.resolvedInputs.indexed)
          reviewIdentifier(
            context,
            label: loc.sendReviewInput(i + 1),
            value: input.address ?? input.previousTxId,
            kind: input.address == null
                ? ReviewIdentifierKind.transactionId
                : ReviewIdentifierKind.address,
            network: tx.network,
            detail: money.sats(input.valueSat),
          ),
      if (toLabel != null && outputs.length == 1)
        reviewIdentifier(
          context,
          label: loc.coreScreensToLabel,
          value: toLabel,
          kind: ReviewIdentifierKind.address,
          network: tx.network,
        )
      else
        for (final output in outputs)
          reviewIdentifier(
            context,
            label: paid == null
                ? loc.sendReviewOutput(output.index + 1)
                : loc.sendToRecipientNumber(output.index + 1),
            value: output.address ?? output.scriptPubKeyHex,
            kind: output.address == null
                ? ReviewIdentifierKind.copyOnly
                : ReviewIdentifierKind.address,
            network: tx.network,
            detail: money.sats(output.valueSat),
          ),
      if (tx.changeOutput case final change?)
        reviewIdentifier(
          context,
          label: loc.sendReviewChange,
          value: change.address ?? change.scriptPubKeyHex,
          kind: change.address == null
              ? ReviewIdentifierKind.copyOnly
              : ReviewIdentifierKind.address,
          network: tx.network,
          detail: money.sats(change.valueSat),
        ),
      if (tx.feeRate case final rate?)
        reviewText(
          loc.coreScreensFeeRateLabel,
          loc.coreScreensFeeRateValue(rate.toStringAsFixed(1)),
        ),
      reviewFees(
        context,
        fee == null
            ? null
            : BullFeeSheet(
                title: loc.txDetailsFeeDetails,
                rows: [
                  BullFeeLine(
                    label: loc.coreScreensNetworkFeesLabel,
                    value: money.sats(fee, sign: BullAmountSign.debit),
                  ),
                ],
                total: BullFeeLine(
                  label: loc.txDetailsTotalFees,
                  value: money.sats(fee, sign: BullAmountSign.debit),
                ),
                explanation: loc.txDetailsFeeExplanation,
              ),
        unavailable: loc.mempoolServerStatusUnknown,
      ),
      if (paid != null && fee != null)
        reviewText(
          loc.sendTotalDebited,
          money.sats(paid + fee, sign: BullAmountSign.debit),
        ),
    ];
    return details;
  }
}
