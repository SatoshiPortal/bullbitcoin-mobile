import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_pricer/bull_pricer.dart' show BitcoinPrice;
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, Sats;

import 'ark_amount.dart';

class ArkReviewAddress extends StatelessWidget {
  final String label;
  final String address;
  final BitcoinNetwork? network;

  const ArkReviewAddress({
    super.key,
    required this.label,
    required this.address,
    this.network,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final onExplorer = AddressIdentifierSheet.explorerAction(
      context,
      address: address,
      network: network,
      failureMessage: loc.unavailable,
    );
    return ArkReviewAddressRow(
      label: label,
      address: address,
      copyLabel: loc.copy,
      copiedMessage: loc.copied,
      shareLabel: loc.detailsShare,
      onShare: AddressIdentifierSheet.shareAction(
        context,
        address: address,
        failureMessage: loc.unavailable,
      ),
      explorerLabel: onExplorer == null ? null : loc.detailsViewInExplorer,
      onExplorer: onExplorer,
    );
  }
}

Widget arkReviewCopy(BuildContext context, String label, String value) =>
    ArkReviewCopyRow(
      label: label,
      value: value,
      copiedMessage: context.loc.copied,
    );

Widget arkReviewDestination(
  BuildContext context,
  String label,
  String value,
  ArkDestinationKind? kind,
  BitcoinNetwork network,
) => kind == ArkDestinationKind.bolt11
    ? arkReviewCopy(context, label, value)
    : ArkReviewAddress(
        label: label,
        address: value,
        network: kind == ArkDestinationKind.bitcoin ? network : null,
      );

ArkReviewRow arkReviewRow(String label, String value) =>
    ArkReviewRow(label: label, value: value);

String arkReviewAmount(
  BuildContext context,
  Sats amount,
  BullAmountSign sign,
) => arkAmountsVisible(context)
    ? bullSignedAmount(
        formatArkSats(context, amount),
        amount == Sats.zero ? BullAmountSign.none : sign,
      )
    : context.loc.hiddenAmount;

Widget arkReviewFees(
  BuildContext context, {
  required Sats total,
  required List<({String label, String value})> lines,
  String? totalLabel,
  bool estimated = false,
  String explanation = '',
}) {
  final loc = context.loc;
  final label = loc.sendReviewFees;
  final value = arkReviewAmount(context, total, BullAmountSign.debit);
  final text = estimated && arkAmountsVisible(context) ? '≈ $value' : value;
  return ArkReviewFeeRow(
    label: label,
    value: text,
    total: value,
    title: loc.txDetailsFeeDetails,
    totalLabel: totalLabel ?? loc.txDetailsTotalFees,
    lines: lines,
    explanation: explanation,
  );
}

List<Widget> arkPaymentReview(
  BuildContext context,
  ArkQuote quote,
  BitcoinPrice? price, {
  ArkDestinationKind? destinationKind,
}) {
  final loc = context.loc;
  final visible = arkAmountsVisible(context);
  final kind = quote.destinationKind ?? destinationKind;
  final destination = quote.destination;
  final onExplorer = destination != null && kind == ArkDestinationKind.bitcoin
      ? AddressIdentifierSheet.explorerAction(
          context,
          address: destination,
          network: quote.account.network,
          failureMessage: loc.unavailable,
        )
      : null;
  return [
    if (quote.cancelsExit) ...[
      BullNotice(
        body: '${loc.paymentCancelsExit} ${loc.emergencyOnlyBody}',
        tone: BullNoticeTone.warning,
        tinted: true,
      ),
      const Gap(BullSpacing.md),
    ],
    ArkPaymentReviewSummary(
      netSats: quote.net.value,
      fiat: arkFiat(context, quote.net, price),
      destination: destination,
      isInvoice: kind == ArkDestinationKind.bolt11,
      feeSats: quote.fee.value,
      totalDebitSats: quote.amount.value,
      hidden: !visible,
      onShare: destination == null
          ? () {}
          : AddressIdentifierSheet.shareAction(
              context,
              address: destination,
              failureMessage: loc.unavailable,
            ),
      onExplorer: onExplorer,
    ),
  ];
}
