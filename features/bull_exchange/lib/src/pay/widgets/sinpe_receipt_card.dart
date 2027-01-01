import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart';

import '../../payin/views/exchange_order_result.dart';

String formatSinpePhoneNumber(String? phoneNumber, String fallback) {
  if (phoneNumber == null || phoneNumber.isEmpty) {
    return fallback;
  }

  // Remove any existing formatting
  final String cleanNumber = phoneNumber.replaceAll(RegExp(r'[^\d]'), '');

  // Add +506 prefix
  final String formattedNumber = '+506$cleanNumber';

  // Add dashes every 4 digits after the prefix
  if (cleanNumber.length >= 4) {
    const String prefix = '+506';
    final String number = cleanNumber;
    final StringBuffer formatted = StringBuffer(prefix);

    for (int i = 0; i < number.length; i += 4) {
      final int end = (i + 4 < number.length) ? i + 4 : number.length;
      formatted.write('-${number.substring(i, end)}');
    }

    return formatted.toString();
  }

  return formattedNumber;
}

class SinpeReceiptCard extends StatelessWidget {
  const SinpeReceiptCard({super.key, required this.order, this.sent = false});

  final FiatPaymentOrder order;
  final bool sent;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final visible = exchangeDetailsAmountsVisible(context);
    BullDetailsTableItem copy(String label, String value, {String? shown}) =>
        BullDetailsTableItem(
          label: label,
          mutedLabel: true,
          singleLineLabel: true,
          displayWidget: BullCopyValue(
            value: value,
            copyLabel: loc.copyDialogButton,
            semanticsLabel: label,
            text: shown,
            copiedMessage: loc.copiedToClipboard,
            textAlign: TextAlign.end,
          ),
        );
    BullDetailsTableItem text(String label, String value) =>
        BullDetailsTableItem(
          label: label,
          mutedLabel: true,
          singleLineLabel: true,
          displayValue: value,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullAmountHero(
          amount: visible
              ? exchangeDetailsFiat(
                  context,
                  order.payoutAmount,
                  order.payoutCurrency,
                )
              : BullUiLocalizations.of(context).amountHidden,
          unit: null,
          sign: visible ? BullAmountSign.debit : BullAmountSign.none,
          status: sent ? loc.paySinpeEnviado : null,
          statusTone: BullStatusTone.success,
        ),
        const Gap(BullSpacing.lg),
        BullDetailsTable(
          framed: false,
          items: [
            copy(loc.paySinpeNumeroOrden, order.orderNumber.toString()),
            if (order.referenceNumber case final value?
                when value.trim().isNotEmpty)
              copy(loc.paySinpeNumeroComprobante, value),
            if (order.beneficiaryName case final value?
                when value.trim().isNotEmpty)
              text(loc.paySinpeBeneficiario, value),
            if (order.beneficiaryAccountNumber case final value?
                when value.trim().isNotEmpty)
              copy(
                loc.paySinpeBeneficiario,
                value,
                shown: formatSinpePhoneNumber(value, value),
              ),
            if (order.originName case final value? when value.trim().isNotEmpty)
              text(loc.paySinpeOrigen, value),
            if (order.originCedula case final value?
                when value.trim().isNotEmpty)
              copy(loc.paySinpeOrigen, value),
          ],
        ),
      ],
    );
  }
}
