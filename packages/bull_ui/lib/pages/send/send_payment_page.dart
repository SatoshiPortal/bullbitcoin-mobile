import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show EdgeInsetsDirectional, FocusScope;
import 'package:primitives/primitives.dart'
    show BitcoinUnit, FormatAmount, Sats;

import 'send_payment_issue.dart';

typedef SendPaymentWalletChoice = ({String id, String label});

typedef SendPaymentAmountData = ({
  BitcoinUnit canonicalUnit,
  TextEditingController? controller,
  int? initialSat,
  String? currencyCode,
  List<BullAmountCurrency> currencies,
  bool isLiquid,
  bool fixedByRequest,
  SendPaymentIssue? error,
  FocusNode? focusNode,
  ValueChanged<BullAmountInputValue>? onEntryChanged,
  bool isMax,
  bool maxLoading,
  BigInt? maxAmountSat,
});

Widget _recipientSummary({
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

Widget _amountField({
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

Widget _fixedAmountField(BuildContext context, Widget field, String message) =>
    Column(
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

Widget _balanceLine(BuildContext context, String label, Widget balance) => Wrap(
  spacing: BullSpacing.xxs,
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
        onTap: onTap,
        child: Text(
          text,
          textAlign: TextAlign.end,
          style: style.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );

Widget _walletPicker({
  required String? value,
  required List<SendPaymentWalletChoice> wallets,
  required ValueChanged<String>? onChanged,
}) => BullDropdown<String>(
  value: value,
  items: [
    for (final wallet in wallets)
      BullPickerItem(value: wallet.id, label: wallet.label),
  ],
  onChanged: onChanged,
);

class _SendAmountEditor extends StatefulWidget {
  final SendPaymentAmountData data;
  final BitcoinUnit unit;
  final ValueChanged<BitcoinUnit> onUnitChanged;

  const _SendAmountEditor({
    required this.data,
    required this.unit,
    required this.onUnitChanged,
  });

  @override
  State<_SendAmountEditor> createState() => _SendAmountEditorState();
}

class _SendAmountEditorState extends State<_SendAmountEditor> {
  TextEditingController? _readOnly;

  String get _initialText => switch (widget.data.initialSat) {
    final sats? => Sats.fromInt(sats).toBitcoinText(widget.data.canonicalUnit),
    null => '',
  };

  @override
  void didUpdateWidget(_SendAmountEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.data.initialSat, oldWidget.data.canonicalUnit) !=
        (widget.data.initialSat, widget.data.canonicalUnit)) {
      _readOnly?.text = _initialText;
    }
  }

  @override
  void dispose() {
    _readOnly?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final field = _amountField(
      canonicalUnit: data.canonicalUnit,
      amountController:
          data.controller ??
          (_readOnly ??= TextEditingController(text: _initialText)),
      bitcoinDisplayUnit: widget.unit,
      onBitcoinUnitChanged: widget.onUnitChanged,
      defaultCurrencyCode: data.currencyCode,
      currencies: data.currencies,
      isLiquid: data.isLiquid,
      error: data.error?.localized(BullUiLocalizations.of(context)),
      readOnly: data.fixedByRequest || data.controller == null,
      focusNode: data.focusNode,
      onEntryChanged: data.onEntryChanged,
      isMax: data.isMax,
      maxLoading: data.maxLoading,
      maxAmountSat: data.maxAmountSat,
    );
    return data.fixedByRequest
        ? _fixedAmountField(
            context,
            field,
            BullUiLocalizations.of(context).sendAmountSetByRequest,
          )
        : field;
  }
}

/// Recipient and amount share a page; the screen owner supplies verified views
/// and callbacks without exposing wallet entities to the layout.
class SendPaymentPage extends StatelessWidget {
  const SendPaymentPage({
    super.key,
    required this.recipient,
    required this.amount,
    required this.balanceSat,
    required this.walletId,
    required this.wallets,
    required this.unit,
    required this.onUnitChanged,
    required this.onWalletChanged,
    required this.onBack,
    required this.onSettings,
    required this.onMax,
    required this.onContinue,
    this.recipientReady = false,
    this.isBusy = false,
    this.showMax = true,
    this.showSettings = true,
    this.onEditRecipient,
    this.onConsolidate,
  });

  final Widget recipient;
  final SendPaymentAmountData? amount;
  final int? balanceSat;
  final String? walletId;
  final List<SendPaymentWalletChoice> wallets;
  final BitcoinUnit unit;
  final ValueChanged<BitcoinUnit> onUnitChanged;
  final ValueChanged<String>? onWalletChanged;
  final VoidCallback onBack;
  final VoidCallback? onSettings;
  final VoidCallback? onMax;
  final VoidCallback? onContinue;
  final bool recipientReady;
  final bool isBusy;
  final bool showMax;
  final bool showSettings;
  final VoidCallback? onEditRecipient;
  final VoidCallback? onConsolidate;

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    return BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.sendTitle, onBack: onBack),
            BullStepBar(
              labels: [copy.sendRecipient, copy.sendAmount, copy.sendConfirm],
              currentStep: recipientReady ? 1 : 0,
              semanticLabel: (index, label) => '${index + 1}: $label',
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
                      Text(copy.sendTo, style: context.bullType.body),
                      const Gap(BullSpacing.xs),
                      if (recipientReady)
                        _recipientSummary(
                          address: recipient,
                          editLabel: copy.sendEdit,
                          onEdit: onEditRecipient,
                        )
                      else
                        recipient,
                      if (recipientReady) ...[
                        const Gap(BullSpacing.lg),
                        Text(copy.sendFrom, style: context.bullType.body),
                        const Gap(BullSpacing.xs),
                        _walletPicker(
                          value: walletId,
                          wallets: wallets,
                          onChanged: onWalletChanged,
                        ),
                        const Gap(BullSpacing.lg),
                        Text(
                          copy.sendAmount,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Gap(BullSpacing.xs),
                        if (amount case final data?)
                          _SendAmountEditor(
                            data: data,
                            unit: unit,
                            onUnitChanged: onUnitChanged,
                          ),
                        const Gap(BullSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: _balanceLine(
                                context,
                                copy.sendBalance,
                                switch (balanceSat) {
                                  final sats? => sendBalanceValue(
                                    unit == BitcoinUnit.sats
                                        ? FormatAmount.sats(sats)
                                        : '${Sats.fromInt(sats).toBitcoinText(unit)} ${unit.code}',
                                    context.bullType.body,
                                    () => onUnitChanged(
                                      unit == BitcoinUnit.btc
                                          ? BitcoinUnit.sats
                                          : BitcoinUnit.btc,
                                    ),
                                  ),
                                  null => const SizedBox.shrink(),
                                },
                              ),
                            ),
                            if (showMax)
                              Padding(
                                padding: const EdgeInsets.only(
                                  right: BullSpacing.xs,
                                ),
                                child: BullFieldAction(
                                  label: copy.swapMax,
                                  onPressed: onMax,
                                ),
                              ),
                          ],
                        ),
                        if (onConsolidate case final consolidate?) ...[
                          const Gap(BullSpacing.md),
                          BullAlertCard(
                            title: copy.consolidationRequiredTitle,
                            onTap: consolidate,
                          ),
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
                      label: copy.sendAdvancedSettings,
                      onPressed: onSettings,
                    ),
                    const Gap(BullSpacing.md),
                  ],
                  BullButton.primary(
                    label: copy.sendContinue,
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
}
