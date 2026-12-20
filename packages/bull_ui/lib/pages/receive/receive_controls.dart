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

  /// The amount is the screen: large, unframed (the Lightning amount step).
  final bool hero;

  /// False hides the currency button beside the amount.
  final bool showCurrencyMenu;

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
    this.hero = false,
    this.showCurrencyMenu = true,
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
    hero: hero,
    showCurrencyMenu: showCurrencyMenu,
  );
}

/// The optional amount of a Bitcoin or Liquid request, inside "More options"
/// (prototype `r-btc-more`): a row that opens [ReceiveAmountRequestSheet].
class ReceiveAmountRequestRow extends StatelessWidget {
  final int? sats;
  final VoidCallback? onTap;

  const ReceiveAmountRequestRow({
    super.key,
    required this.sats,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return BullAmountRequestField(
      sats: sats,
      addLabel: loc.receiveAddAmount,
      optionalLabel: loc.receiveOptional,
      editLabel: loc.receiveEdit,
      onTap: onTap,
    );
  }
}

/// Where the amount to request is typed (prototype `r-options`): a title,
/// the amount and a Done button.
class ReceiveAmountRequestSheet extends StatelessWidget {
  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(
        context: context,
        avoidKeyboard: true,
        child: child,
      );

  final Widget amountInput;
  final VoidCallback onDone;

  const ReceiveAmountRequestSheet({
    super.key,
    required this.amountInput,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xs,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              loc.receiveRequestAmount,
              style: context.bullType.sheetTitle,
            ),
          ),
          const Gap(BullSpacing.md),
          amountInput,
          const Gap(BullSpacing.md),
          BullButton.primary(
            label: loc.receiveDone,
            uppercase: true,
            onPressed: onDone,
          ),
        ],
      ),
    );
  }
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
