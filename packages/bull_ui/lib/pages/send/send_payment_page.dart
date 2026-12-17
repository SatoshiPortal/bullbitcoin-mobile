import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show EdgeInsetsDirectional, FocusScope;
import 'package:primitives/primitives.dart' show BitcoinUnit;

Widget sendRecipientSummary({
  required Widget address,
  required String editLabel,
  required VoidCallback? onEdit,
}) => BullBorderedTile(
  onTap: null,
  padding: const EdgeInsetsDirectional.only(
    start: BullSpacing.md,
    top: BullSpacing.xs,
    end: BullSpacing.xs,
    bottom: BullSpacing.xs,
  ),
  child: Row(
    children: [
      Expanded(child: address),
      const Gap(BullSpacing.sm),
      BullFieldAction(
        icon: BullIcons.edit,
        label: editLabel,
        onPressed: onEdit,
      ),
    ],
  ),
);

Widget sendAmountField({
  required BitcoinUnit canonicalUnit,
  required TextEditingController amountController,
  required BitcoinUnit bitcoinDisplayUnit,
  required ValueChanged<BitcoinUnit> onBitcoinUnitChanged,
  required String? defaultCurrencyCode,
  required List<BullAmountCurrency> currencies,
  required bool isLiquid,
  required String? error,
  bool readOnly = false,
  FocusNode? focusNode,
  ValueChanged<BullAmountInputValue>? onEntryChanged,
  bool isMax = false,
  bool maxLoading = false,
  BigInt? maxAmountSat,
}) => BullAmountInput(
  inCard: true,
  framed: true,
  canonicalUnit: canonicalUnit,
  amountController: amountController,
  bitcoinDisplayUnit: bitcoinDisplayUnit,
  onBitcoinUnitChanged: onBitcoinUnitChanged,
  defaultCurrencyCode: defaultCurrencyCode,
  currencies: currencies,
  isLiquid: isLiquid,
  error: error,
  readOnly: readOnly,
  focusNode: focusNode,
  onEntryChanged: onEntryChanged,
  isMax: isMax,
  maxLoading: maxLoading,
  maxAmountSat: maxAmountSat,
);

Widget sendFixedAmountField(
  BuildContext context,
  Widget field,
  String message,
) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    field,
    const Gap(BullSpacing.xs),
    Text(
      message,
      style: context.bullType.label.copyWith(
        color: context.bull.textMuted,
        fontWeight: FontWeight.w400,
      ),
    ),
  ],
);

Widget sendBalanceLine(BuildContext context, String label, Widget balance) =>
    Wrap(
      spacing: BullSpacing.xxs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        balance,
      ],
    );

Widget sendBalanceValue(String text, TextStyle style, VoidCallback onTap) =>
    Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: BullSizes.touchTarget,
            minHeight: BullSizes.touchTarget,
          ),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              text,
              textAlign: TextAlign.end,
              style: style.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );

Widget sendWalletPicker({
  required String? value,
  required List<({String id, String label})> wallets,
  required ValueChanged<String>? onChanged,
}) => BullDropdown<String>(
  value: value,
  items: [
    for (final wallet in wallets)
      BullPickerItem(value: wallet.id, label: wallet.label),
  ],
  onChanged: onChanged,
);

/// Recipient and amount share a page; the screen owner supplies verified views
/// and callbacks without exposing wallet entities to the layout.
class SendPaymentPage extends StatelessWidget {
  const SendPaymentPage({
    super.key,
    required this.title,
    required this.stepLabels,
    required this.stepSemanticLabel,
    required this.recipientLabel,
    required this.recipient,
    required this.amountLabel,
    required this.amount,
    required this.balance,
    required this.fromLabel,
    required this.wallet,
    required this.maxLabel,
    required this.settingsLabel,
    required this.continueLabel,
    required this.onBack,
    required this.onSettings,
    required this.onMax,
    required this.onContinue,
    this.recipientReady = false,
    this.isBusy = false,
    this.showMax = true,
    this.showSettings = true,
    this.extra,
  });

  final String title;
  final List<String> stepLabels;
  final String Function(int, String) stepSemanticLabel;
  final String recipientLabel;
  final Widget recipient;
  final String amountLabel;
  final Widget amount;
  final Widget balance;
  final String fromLabel;

  /// The source wallet picker, shown under the recipient once it is valid.
  final Widget wallet;
  final String maxLabel;
  final String settingsLabel;
  final String continueLabel;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final VoidCallback? onMax;
  final VoidCallback? onContinue;
  final bool recipientReady;
  final bool isBusy;
  final bool showMax;
  final bool showSettings;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    resizeToAvoidBottomInset: true,
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullTopBar(title: title, onBack: onBack),
          BullStepBar(
            labels: stepLabels,
            currentStep: recipientReady ? 1 : 0,
            semanticLabel: stepSemanticLabel,
          ),
          Expanded(
            // Tapping outside a field closes the keyboard: the iOS number pad
            // has no key to do it.
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: SingleChildScrollView(
                reverse:
                    recipientReady &&
                    MediaQuery.viewInsetsOf(context).bottom > 0,
                padding: const EdgeInsets.all(BullSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(recipientLabel, style: context.bullType.body),
                    const Gap(BullSpacing.xs),
                    recipient,
                    if (recipientReady) ...[
                      const Gap(BullSpacing.lg),
                      Text(fromLabel, style: context.bullType.body),
                      const Gap(BullSpacing.xs),
                      wallet,
                      const Gap(BullSpacing.lg),
                      Text(
                        amountLabel,
                        style: context.bullType.body.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const Gap(BullSpacing.xs),
                      amount,
                      const Gap(BullSpacing.md),
                      Row(
                        children: [
                          Expanded(child: balance),
                          if (showMax)
                            Padding(
                              padding: const EdgeInsets.only(
                                right: BullSpacing.xs,
                              ),
                              child: BullFieldAction(
                                label: maxLabel,
                                onPressed: onMax,
                              ),
                            ),
                        ],
                      ),
                      if (extra case final widget?) ...[
                        const Gap(BullSpacing.md),
                        widget,
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              0,
              BullSpacing.md,
              BullSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showSettings &&
                    MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                  BullSettingsEntryTile(
                    label: settingsLabel,
                    onPressed: onSettings,
                  ),
                  const Gap(BullSpacing.md),
                ],
                BullButton.primary(
                  label: continueLabel,
                  onPressed: isBusy ? null : onContinue,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
