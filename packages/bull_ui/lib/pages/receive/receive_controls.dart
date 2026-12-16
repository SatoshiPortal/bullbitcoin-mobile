import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

typedef ReceiveAmountQuote = ({
  String code,
  int decimals,
  double? price,
  DateTime? priceAt,
});

class ReceiveAmountField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool readOnly;
  final bool isLiquid;
  final bool framed;
  final String? emptyEquivalent;
  final String? defaultCurrencyCode;
  final String? initialCurrencyCode;
  final List<ReceiveAmountQuote> currencies;
  final ValueChanged<BullAmountInputValue> onEntryChanged;
  final String? error;

  const ReceiveAmountField({
    super.key,
    required this.controller,
    this.focusNode,
    required this.readOnly,
    required this.isLiquid,
    required this.framed,
    this.emptyEquivalent,
    required this.defaultCurrencyCode,
    this.initialCurrencyCode,
    required this.currencies,
    required this.onEntryChanged,
    this.error,
  });

  @override
  Widget build(BuildContext context) => BullAmountInput(
    canonicalUnit: BitcoinUnit.sats,
    amountController: controller,
    focusNode: focusNode,
    readOnly: readOnly,
    isLiquid: isLiquid,
    framed: framed,
    emptyEquivalent: emptyEquivalent,
    defaultCurrencyCode: defaultCurrencyCode,
    initialCurrencyCode: initialCurrencyCode,
    currencies: [
      for (final currency in currencies)
        BullAmountCurrency(
          code: currency.code,
          decimals: currency.decimals,
          price: currency.price,
          priceAt: currency.priceAt,
        ),
    ],
    onEntryChanged: onEntryChanged,
    error: error,
  );
}

class ReceiveInvoicePreview extends StatelessWidget {
  final String data;
  final String title;
  final String copyLabel;
  final String copiedMessage;
  final String clipboardText;

  const ReceiveInvoicePreview({
    super.key,
    required this.data,
    required this.title,
    required this.copyLabel,
    required this.copiedMessage,
    required this.clipboardText,
  });

  @override
  Widget build(BuildContext context) => BullInvoiceViewer(
    data,
    title: title,
    copyLabel: copyLabel,
    copiedMessage: copiedMessage,
    clipboardText: clipboardText,
    style: context.bullType.body.copyWith(decorationThickness: 1.5),
  );

  static Future<void> showDetail(
    BuildContext context, {
    required String data,
    required String title,
    required String copyLabel,
    required String copiedMessage,
    required String clipboardText,
  }) => BullInvoiceViewer.showDetail(
    context,
    data: data,
    title: title,
    copyLabel: copyLabel,
    copiedMessage: copiedMessage,
    clipboardText: clipboardText,
  );
}

class ReceiveLiquidDisclosure extends StatelessWidget {
  final String label;
  final String semanticLabel;
  final String title;
  final String body;
  final String closeLabel;

  const ReceiveLiquidDisclosure({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.title,
    required this.body,
    required this.closeLabel,
  });

  @override
  Widget build(BuildContext context) => BullDisclosureLink(
    label: label,
    semanticLabel: semanticLabel,
    title: title,
    body: body,
    closeLabel: closeLabel,
  );
}

void showReceiveCopiedMessage(BuildContext context, String message) =>
    BullSnackBar.show(context, message: message);
