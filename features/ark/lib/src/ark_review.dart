import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:bull_pricer/bull_pricer.dart' show BitcoinPrice;
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, Sats;

import 'ark_amount.dart';
import 'presentation/ark_l10n.dart';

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
    final text = bullShortIdentifier(address);
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullTextLink(
        text: text,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $text',
        onTap: () => AddressIdentifierSheet.show(
          context,
          title: label,
          address: address,
          network: network,
          copyLabel: loc.copy,
          copiedMessage: loc.copied,
          shareLabel: loc.detailsShare,
          explorerLabel: loc.detailsViewInExplorer,
          failureMessage: loc.unavailable,
        ),
      ),
    );
  }
}

Widget arkReviewCopy(BuildContext context, String label, String value) {
  final text = bullShortIdentifier(value);
  return BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullCopyValue(
      value: value,
      text: text,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $text',
      copiedMessage: context.loc.copied,
    ),
  );
}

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

BullDetailsTableItem arkReviewRow(String label, String value) =>
    BullDetailsTableItem(label: label, displayValue: value, mutedLabel: true);

String arkReviewAmount(
  BuildContext context,
  Sats amount,
  BullAmountSign sign,
) => bullSignedAmount(
  formatArkSats(context, amount),
  amount == Sats.zero ? BullAmountSign.none : sign,
);

Widget arkReviewFees(
  BuildContext context, {
  required String label,
  required Sats total,
  List<BullFeeLine> lines = const [],
  String explanation = '',
}) {
  final value = arkReviewAmount(context, total, BullAmountSign.debit);
  return BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullTextLink(
      text: value,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $value',
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: label,
          rows: lines,
          total: BullFeeLine(
            label: lines.isEmpty ? label : context.loc.totalLabel,
            value: value,
          ),
          explanation: explanation,
        ),
      ),
    ),
  );
}

List<Widget> arkPaymentReview(
  BuildContext context,
  ArkQuote quote,
  BitcoinPrice? price, {
  ArkDestinationKind? destinationKind,
}) {
  final loc = context.loc;
  return [
    BullAmountHero(
      amount: formatArkSatsMagnitude(context, quote.amount),
      unit: loc.satsUnit,
      sign: BullAmountSign.debit,
      fiat: arkFiatText(context, quote.amount, price, approximate: true),
      status: loc.confirmSend,
    ),
    const Gap(BullSpacing.lg),
    BullDetailsTable(
      framed: false,
      items: [
        arkReviewRow(loc.fromLabel, loc.title),
        if (quote.destination case final value?)
          arkReviewDestination(
            context,
            loc.toLabel,
            value,
            quote.destinationKind ?? destinationKind,
            quote.account.network,
          )
        else
          arkReviewRow(loc.toLabel, loc.unknown),
        arkReviewRow(
          loc.amountLabel,
          arkReviewAmount(context, quote.net, BullAmountSign.credit),
        ),
        arkReviewFees(context, label: loc.networkFees, total: quote.fee),
      ],
    ),
  ];
}
