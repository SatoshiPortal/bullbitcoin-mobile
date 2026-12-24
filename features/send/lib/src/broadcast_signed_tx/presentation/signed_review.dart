import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:bull_ui/bull_ui.dart';
import 'package:send_pages/send_pages.dart'
    show BroadcastReviewDetails, BroadcastReviewIdentifier;
import 'package:primitives/primitives.dart';

import '../../send_localizations.dart';
import '../domain/reviewable_transaction.dart';

final class SignedReview {
  final BuildContext context;
  final ReviewableTransaction transaction;
  const SignedReview(this.context, this.transaction);

  BroadcastReviewDetails details() {
    final loc = context.loc;
    final tx = transaction;
    final fee = tx.feeSat;
    final paid = tx.sendAmountSat;
    final outputs = tx.recipientOutputs;
    BroadcastReviewIdentifier identifier({
      required String value,
      int position = 0,
      bool address = false,
      bool txid = false,
      int? sats,
    }) => (
      position: position,
      value: value,
      amountSat: sats,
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
    return (
      transactionId: identifier(value: tx.txid, txid: true),
      inputs: [
        for (final (i, input) in tx.resolvedInputs.indexed)
          identifier(
            position: i + 1,
            value: input.address ?? input.previousTxId,
            address: input.address != null,
            txid: input.address == null,
            sats: input.valueSat,
          ),
      ],
      recipients: [
        for (final output in outputs)
          identifier(
            position: output.index + 1,
            value: output.address ?? output.scriptPubKeyHex,
            address: output.address != null,
            sats: output.valueSat,
          ),
      ],
      change: change == null
          ? null
          : identifier(
              value: change.address ?? change.scriptPubKeyHex,
              address: change.address != null,
              sats: change.valueSat,
            ),
      satPerVbyte: tx.feeRate,
      feeSat: fee,
      totalDebitedSat: paid == null || fee == null ? null : paid + fee,
      totalOutputsSat: tx.totalOutputsSat,
      paidSat: paid,
    );
  }
}
