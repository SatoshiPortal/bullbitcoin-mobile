import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:primitives/primitives.dart';

import 'send_localizations.dart';

/// Resolved display preferences shared by the send and signed-tx review.
final class ReviewMoney {
  final NumberFormat _sats;
  final NumberFormat _bitcoin;
  final String _hiddenAmount;
  final bool hidden;

  ReviewMoney(BuildContext context)
    : _sats = NumberFormat.decimalPattern(bullDateLocale(context)),
      _bitcoin = NumberFormat.decimalPattern(bullDateLocale(context))
        ..maximumFractionDigits = BitcoinUnit.btc.decimals,
      _hiddenAmount = BullUiLocalizations.of(context).amountHidden,
      hidden = switch (BullAmountScope.maybeOf(context)?.snapshot) {
        BullAmountSnapshot(isReady: true, hideAmounts: false) => false,
        _ => true,
      };

  String magnitude(int sats, BitcoinUnit unit) => hidden
      ? _hiddenAmount
      : unit == BitcoinUnit.sats
      ? _sats.format(sats.abs())
      : _bitcoin.format(ConvertAmount.satsToBtc(sats.abs()));

  String sats(int value, {BullAmountSign sign = BullAmountSign.none}) =>
      '${bullSignedAmount(magnitude(value, BitcoinUnit.sats), hidden ? BullAmountSign.none : sign)} ${BitcoinUnit.sats.code}';
}

Widget reviewIdentifier(
  BuildContext context, {
  required String label,
  required String value,
  required ReviewIdentifierKind kind,
  Network? network,
  String? detail,
  Widget? amount,
}) {
  final loc = context.loc;
  final shortened = bullShortIdentifier(value);
  final name = '$label: $shortened';
  final link = value.isEmpty
      ? Text(loc.coreScreensUnknown, textAlign: .end)
      : kind == ReviewIdentifierKind.address
      ? sendReviewLink(
          shortened,
          name,
          () => openReviewAddress(context, label, value, network),
        )
      : kind == ReviewIdentifierKind.transactionId
      ? BullTextLink(
          text: shortened,
          textAlign: .end,
          semanticsLabel: name,
          onTap: () => BullBottomSheet.show<void>(
            context: context,
            child: BullIdentifierSheet(
              title: label,
              value: value,
              copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
              copiedMessage: loc.copiedToClipboard,
              splitTransactionId: true,
              shareLabel: loc.txDetailsShare,
              onShare: () async {
                if (await BullIdentifierShare.share(context, value) case Err()
                    when context.mounted) {
                  BullSnackBar.show(
                    context,
                    message: loc.oopsSomethingWentWrong,
                  );
                }
              },
            ),
          ),
        )
      : BullCopyValue(
          value: value,
          text: shortened,
          textAlign: .end,
          semanticsLabel: name,
          copiedMessage: loc.copiedToClipboard,
        );
  return sendReviewRow(
    label,
    amount == null
        ? link
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [link, amount],
          ),
    detail: detail,
  );
}

enum ReviewIdentifierKind { address, transactionId, copyOnly }

void openReviewAddress(
  BuildContext context,
  String label,
  String address,
  Network? network,
) {
  final loc = context.loc;
  AddressIdentifierSheet.show(
    context,
    title: label,
    address: address,
    network: network,
    copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
    copiedMessage: loc.copiedToClipboard,
    shareLabel: loc.txDetailsShare,
    explorerLabel: loc.viewerViewInExplorer,
    failureMessage: loc.oopsSomethingWentWrong,
  );
}

Widget reviewFees(
  BuildContext context,
  BullFeeSheet? sheet, {
  String? detail,
  bool approximate = false,
  String? unavailable,
}) {
  return sendReviewFeeRow(
    context,
    label: context.loc.sendReviewFees,
    sheet: sheet,
    detail: detail,
    approximate: approximate,
    unavailable: unavailable,
  );
}
