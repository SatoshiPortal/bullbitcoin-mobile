import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppBar,
        EdgeInsetsDirectional,
        Form,
        FormState,
        Icon,
        IconButton,
        Icons,
        Image,
        ImageProvider,
        PreferredSize,
        Scaffold,
        Size;
import 'package:primitives/primitives.dart' show BitcoinUnit;

typedef SwapWalletOption<T> = ({T value, String label, ImageProvider logo});

class SwapFormErrorContent extends StatelessWidget {
  final String message;

  const SwapFormErrorContent({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Text(
    message,
    style: context.bullType.label.copyWith(color: context.appColors.error),
    maxLines: 4,
  );
}

typedef SwapCurrencyQuote = ({
  String code,
  int decimals,
  double? price,
  DateTime? priceAt,
});

class SwapPage extends StatelessWidget {
  static const _actionHeight = 52.0;
  static const _actionGap = 16.0;
  static const _actionsPadding = EdgeInsets.fromLTRB(16, 8, 16, 16);

  final String title;
  final String doneLabel;
  final bool loading;
  final GlobalKey<FormState>? formKey;
  final String description;
  final ({String label, bool value, ValueChanged<bool>? onChanged})
  transferMode;
  final Widget from;
  final Widget to;
  final Widget amount;
  final Widget balance;
  final Widget? consolidation;
  final Widget? error;
  final ({String label, bool value, ValueChanged<bool>? onChanged})? feeMode;
  final String continueLabel;
  final VoidCallback? onContinue;
  final ({String label, VoidCallback onPressed})? advanced;

  const SwapPage({
    super.key,
    required this.title,
    required this.doneLabel,
    this.loading = false,
    this.formKey,
    required this.description,
    required this.transferMode,
    required this.from,
    required this.to,
    required this.amount,
    required this.balance,
    this.consolidation,
    this.error,
    this.feeMode,
    required this.continueLabel,
    this.onContinue,
    this.advanced,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: loading,
          backgroundColor: context.appColors.onPrimary,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: BullKeyboardActions(
        doneText: doneLabel,
        disableScroll: true,
        child: Form(
          key: formKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Keep the action pinned except where split-screen or the
              // keyboard leaves too little space for a separate form.
              final footerHeight =
                  _actionsPadding.vertical +
                  _actionHeight +
                  (advanced == null ? 0 : _actionHeight + _actionGap);
              final pinActions = constraints.maxHeight >= footerHeight * 2;
              final actions = _actions();
              return Column(
                crossAxisAlignment: .stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                const Gap(12),
                                BullInfoCard(
                                  description: description,
                                  tagColor: context.appColors.inverseSurface,
                                  bgColor: context.appColors.inverseSurface
                                      .withValues(alpha: 0.1),
                                ),
                                const Gap(12),
                                _SwapToggle(
                                  label: transferMode.label,
                                  value: transferMode.value,
                                  onChanged: transferMode.onChanged,
                                ),
                                const Gap(12),
                                from,
                                to,
                                const Gap(12),
                                amount,
                                const Gap(12),
                                balance,
                                const Gap(12),
                                consolidation ?? const SizedBox.shrink(),
                                error ?? const SizedBox.shrink(),
                                if (feeMode case final feeMode?)
                                  Column(
                                    children: [
                                      const Gap(24),
                                      _SwapToggle(
                                        label: feeMode.label,
                                        value: feeMode.value,
                                        onChanged: feeMode.onChanged,
                                      ),
                                    ],
                                  )
                                else
                                  const SizedBox.shrink(),
                                const Gap(12),
                              ],
                            ),
                          ),
                          if (!pinActions) actions,
                        ],
                      ),
                    ),
                  ),
                  if (pinActions) actions,
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _actions() => Padding(
    padding: _actionsPadding,
    child: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        if (advanced case final advanced?) ...[
          BullSettingsEntryTile(
            label: advanced.label,
            onPressed: advanced.onPressed,
          ),
          const Gap(_actionGap),
        ],
        BullButton.primary(
          label: continueLabel,
          height: _actionHeight,
          onPressed: onContinue,
        ),
      ],
    ),
  );
}

class SwapDestinationFields extends StatelessWidget {
  final String reverseTooltip;
  final VoidCallback? onReverse;
  final Widget wallet;

  const SwapDestinationFields({
    super.key,
    required this.reverseTooltip,
    required this.onReverse,
    required this.wallet,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Align(
        alignment: Alignment.centerRight,
        child: IconButton(
          tooltip: reverseTooltip,
          icon: Icon(Icons.swap_vert, color: context.appColors.primary),
          onPressed: onReverse,
        ),
      ),
      wallet,
    ],
  );
}

class SwapExternalDestinationFields extends StatelessWidget {
  final Widget address;

  const SwapExternalDestinationFields({super.key, required this.address});

  @override
  Widget build(BuildContext context) =>
      Column(children: [const Gap(12), address]);
}

class SwapWalletField<T> extends StatelessWidget {
  final String label;
  final T? selected;
  final List<SwapWalletOption<T>> wallets;
  final bool loading;
  final String requiredMessage;
  final ValueChanged<T> onChanged;

  const SwapWalletField({
    super.key,
    required this.label,
    required this.selected,
    required this.wallets,
    required this.loading,
    required this.requiredMessage,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      Text(
        label,
        style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      ),
      const Gap(4),
      if (loading)
        const BullShimmerLine()
      else
        BullDropdown<T>(
          items: [
            for (final wallet in wallets)
              BullPickerItem(
                value: wallet.value,
                label: wallet.label,
                leading: Image(image: wallet.logo, width: 20, height: 20),
              ),
          ],
          value: selected,
          validator: (value) => value == null ? requiredMessage : null,
          onChanged: onChanged,
        ),
    ],
  );
}

class SwapAmountField extends StatelessWidget {
  final String label;
  final BitcoinUnit canonicalUnit;
  final TextEditingController amountController;
  final FocusNode? focusNode;
  final bool readOnly;
  final String? defaultCurrencyCode;
  final bool isLiquid;
  final bool isMax;
  final bool maxLoading;
  final BigInt? maxAmountSat;
  final List<SwapCurrencyQuote> currencies;
  final ValueChanged<BullAmountInputValue> onEntryChanged;
  final String? error;

  const SwapAmountField({
    super.key,
    required this.label,
    required this.canonicalUnit,
    required this.amountController,
    this.focusNode,
    required this.readOnly,
    required this.defaultCurrencyCode,
    required this.isLiquid,
    required this.isMax,
    required this.maxLoading,
    required this.maxAmountSat,
    required this.currencies,
    required this.onEntryChanged,
    this.error,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      Text(
        label,
        style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      ),
      const Gap(BullSpacing.xs),
      BullAmountInput(
        canonicalUnit: canonicalUnit,
        amountController: amountController,
        focusNode: focusNode,
        inCard: true,
        framed: true,
        readOnly: readOnly,
        defaultCurrencyCode: defaultCurrencyCode,
        isLiquid: isLiquid,
        isMax: isMax,
        maxLoading: maxLoading,
        maxAmountSat: maxAmountSat,
        currencies: [
          for (final quote in currencies)
            BullAmountCurrency(
              code: quote.code,
              decimals: quote.decimals,
              price: quote.price,
              priceAt: quote.priceAt,
            ),
        ],
        onEntryChanged: onEntryChanged,
        error: error,
      ),
    ],
  );
}

class SwapAvailableBalance extends StatelessWidget {
  final String label;
  final String balance;
  final String maxLabel;
  final VoidCallback? onMax;

  const SwapAvailableBalance({
    super.key,
    required this.label,
    required this.balance,
    required this.maxLabel,
    required this.onMax,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        label,
        style: context.bullType.label.copyWith(
          color: context.appColors.secondary,
        ),
      ),
      const Gap(4),
      // Let a missing balance wrap next to MAX.
      Expanded(child: Text(balance, style: context.bullType.label)),
      const Gap(8),
      Padding(
        padding: const EdgeInsetsDirectional.only(end: BullSpacing.xs),
        child: BullButton.secondary(
          size: BullButtonSize.small,
          label: maxLabel,
          height: 48,
          width: 48,
          textStyle: context.bullType.label,
          onPressed: onMax,
        ),
      ),
    ],
  );
}

class _SwapToggle extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SwapToggle({required this.label, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: .spaceBetween,
    children: [
      ExcludeSemantics(
        child: Text(
          label,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
      ),
      BullSwitch(value: value, semanticLabel: label, onChanged: onChanged),
    ],
  );
}
