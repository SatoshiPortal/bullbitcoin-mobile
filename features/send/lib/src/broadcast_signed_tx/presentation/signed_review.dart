import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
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

  BroadcastReviewDetails details({String? fromLabel, String? toLabel}) {
    final loc = context.loc;
    final tx = transaction;
    final fee = tx.feeSat;
    final paid = tx.sendAmountSat;
    final outputs = tx.recipientOutputs;
    BroadcastReviewIdentifier identifier({
      required String label,
      required String value,
      bool address = false,
      bool txid = false,
      int? sats,
    }) => (
      label: label,
      value: value,
      detail: sats == null ? null : money.sats(sats),
      isTransactionId: txid,
      onShare: address || txid
          ? () async {
              if (await BullIdentifierShare.share(context, value) case Err()
                  when context.mounted) {
                BullSnackBar.show(context, message: loc.oopsSomethingWentWrong);
              }
            }
          : null,
      onExplore: address
          ? AddressIdentifierSheet.explorerAction(
              context,
              address: value,
              network: tx.network,
              failureMessage: loc.oopsSomethingWentWrong,
            )
          : null,
    );
    final change = tx.changeOutput;
    final rate = tx.feeRate;
    return (
      transactionId: identifier(
        label: loc.transactionDetailLabelTransactionId,
        value: tx.txid,
        txid: true,
      ),
      source: fromLabel != null || tx.resolvedInputs.isEmpty
          ? (
              label: loc.coreScreensFromLabel,
              value: fromLabel ?? loc.coreScreensUnknown,
            )
          : null,
      inputs: [
        if (fromLabel == null)
          for (final (i, input) in tx.resolvedInputs.indexed)
            identifier(
              label: loc.sendReviewInput(i + 1),
              value: input.address ?? input.previousTxId,
              address: input.address != null,
              txid: input.address == null,
              sats: input.valueSat,
            ),
      ],
      recipients: [
        if (toLabel != null && outputs.length == 1)
          identifier(
            label: loc.coreScreensToLabel,
            value: toLabel,
            address: true,
          )
        else
          for (final output in outputs)
            identifier(
              label: paid == null
                  ? loc.sendReviewOutput(output.index + 1)
                  : loc.sendToRecipientNumber(output.index + 1),
              value: output.address ?? output.scriptPubKeyHex,
              address: output.address != null,
              sats: output.valueSat,
            ),
      ],
      change: change == null
          ? null
          : identifier(
              label: loc.sendReviewChange,
              value: change.address ?? change.scriptPubKeyHex,
              address: change.address != null,
              sats: change.valueSat,
            ),
      rate: rate == null
          ? null
          : (
              label: loc.coreScreensFeeRateLabel,
              value: loc.coreScreensFeeRateValue(rate.toStringAsFixed(1)),
            ),
      fees: (
        label: loc.sendReviewFees,
        value: fee == null ? null : money.sats(fee, sign: BullAmountSign.debit),
        unavailable: loc.mempoolServerStatusUnknown,
        sheetTitle: loc.txDetailsFeeDetails,
        networkFeesLabel: loc.coreScreensNetworkFeesLabel,
        totalFeesLabel: loc.txDetailsTotalFees,
        explanation: loc.txDetailsFeeExplanation,
      ),
      totalDebited: paid == null || fee == null
          ? null
          : (
              label: loc.sendTotalDebited,
              value: money.sats(paid + fee, sign: BullAmountSign.debit),
            ),
      unknown: loc.coreScreensUnknown,
      copiedMessage: loc.copiedToClipboard,
      shareLabel: loc.txDetailsShare,
      explorerLabel: loc.viewerViewInExplorer,
    );
  }
}
