import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show FocusManager, Form, FormField, FormState, WrapAlignment;
import 'package:primitives/primitives.dart' show BitcoinUnit;

typedef SwapWalletOption<T> = ({
  T value,
  String label,
  BullWalletBadgeKind badge,
  String? balance,
});

class SwapFormErrorContent extends StatelessWidget {
  final String message;

  const SwapFormErrorContent({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: context.bullType.label.copyWith(color: context.bull.error),
      maxLines: 4,
    ),
  );
}

typedef SwapCurrencyQuote = ({
  String code,
  int decimals,
  double? price,
  DateTime? priceAt,
});

class SwapPage extends StatelessWidget {
  static const _internalSegment = 'internal';
  static const _externalSegment = 'external';
  static const _pinnedFooterPadding = EdgeInsets.fromLTRB(
    BullSpacing.page,
    BullSpacing.xs,
    BullSpacing.page,
    BullSpacing.md,
  );
  static const _inlineFooterPadding = EdgeInsets.only(
    top: BullSpacing.xs,
    bottom: BullSpacing.md,
  );

  final String title;
  final VoidCallback? onBack;
  final String doneLabel;
  final bool initializing;
  final bool loading;
  final GlobalKey<FormState>? formKey;
  final ({bool value, ValueChanged<bool>? onChanged}) transferMode;
  final Widget wallets;
  final Widget amount;
  final Widget balance;
  final Widget? consolidation;
  final Widget? error;
  final ({String label, bool value, ValueChanged<bool>? onChanged})? feeMode;
  final String continueLabel;
  final VoidCallback? onContinue;
  final ({String label, bool active, VoidCallback onPressed})? advanced;

  const SwapPage({
    super.key,
    required this.title,
    this.onBack,
    required this.doneLabel,
    this.initializing = false,
    this.loading = false,
    this.formKey,
    required this.transferMode,
    required this.wallets,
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
  Widget build(BuildContext context) {
    final options = advanced;

    return BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(
              title: title,
              onBack: onBack ?? () => Navigator.maybePop(context),
              actionIcon: options != null ? BullIcons.tune : null,
              actionTooltip: options?.label,
              actionBadge: options?.active ?? false,
              onAction: options?.onPressed,
            ),
            BullFadingLinearProgress(trigger: loading && !initializing),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                excludeFromSemantics: true,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: BullKeyboardActions(
                  doneText: doneLabel,
                  disableScroll: true,
                  child: Form(
                    key: formKey,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final hasFeeMode = feeMode != null;
                        final footerHeight =
                            _pinnedFooterPadding.vertical +
                            BullSizes.button +
                            (hasFeeMode
                                ? BullSizes.touchTarget + BullSpacing.sm
                                : 0);
                        final pinActions =
                            constraints.maxHeight >= footerHeight * 2;
                        final footer = _footer(context, pinned: pinActions);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, bodyConstraints) {
                                  const padding = EdgeInsets.fromLTRB(
                                    BullSpacing.page,
                                    BullSpacing.xs,
                                    BullSpacing.page,
                                    BullSpacing.sm,
                                  );
                                  final minHeight =
                                      bodyConstraints.maxHeight.isFinite
                                      ? bodyConstraints.maxHeight -
                                            padding.vertical
                                      : 0.0;
                                  return SingleChildScrollView(
                                    padding: padding,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: minHeight > 0
                                            ? minHeight
                                            : 0,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              _modeSelector(context),
                                              const Gap(BullSpacing.sm),
                                              wallets,
                                            ],
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: BullSpacing.md,
                                            ),
                                            child: initializing
                                                ? const BullSwapAmountShimmer()
                                                : Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      amount,
                                                      const Gap(BullSpacing.xs),
                                                      balance,
                                                    ],
                                                  ),
                                          ),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (!initializing) ...[
                                                if (consolidation
                                                    case final notice?) ...[
                                                  notice,
                                                  const Gap(BullSpacing.sm),
                                                ],
                                                if (error case final err?) ...[
                                                  err,
                                                  const Gap(BullSpacing.xs),
                                                ],
                                              ],
                                              if (!pinActions) footer,
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            if (pinActions) footer,
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeSelector(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    final selected = transferMode.value ? _externalSegment : _internalSegment;
    final onChanged = transferMode.onChanged;
    return BullSegmented(
      outlined: true,
      controlled: true,
      height: BullSizes.touchTarget,
      items: const {_internalSegment, _externalSegment},
      initialValue: selected,
      disabledItems: onChanged == null
          ? {transferMode.value ? _internalSegment : _externalSegment}
          : const {},
      labelBuilder: (item) => item == _externalSegment
          ? copy.swapSegmentExternal
          : copy.swapSegmentInternal,
      onSelected: (item) {
        if (item != selected) onChanged?.call(item == _externalSegment);
      },
    );
  }

  Widget _footer(BuildContext context, {required bool pinned}) => Padding(
    padding: pinned ? _pinnedFooterPadding : _inlineFooterPadding,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (feeMode case final mode?) ...[
          _SwapToggle(
            label: mode.label,
            value: mode.value,
            onChanged: mode.onChanged,
          ),
          const Gap(BullSpacing.sm),
        ],
        BullButton.primary(
          label: continueLabel,
          uppercase: true,
          onPressed: onContinue,
        ),
      ],
    ),
  );
}

/// Interactive `FROM` / optional `TO` wallet pair card backed by
/// [BullTransferPairCard] and [showBullPickerItemsSheet].
class SwapWalletPairField<T> extends StatelessWidget {
  final String? fromLabel;
  final T? selectedFrom;
  final List<SwapWalletOption<T>> fromWallets;
  final String fromRequiredMessage;
  final ValueChanged<T> onFromChanged;

  final bool showTo;
  final String? toLabel;
  final T? selectedTo;
  final List<SwapWalletOption<T>> toWallets;
  final String? toRequiredMessage;
  final ValueChanged<T>? onToChanged;

  final String? switchTooltip;
  final VoidCallback? onSwitch;
  final bool loading;
  final Widget? attachedDestination;

  const SwapWalletPairField({
    super.key,
    this.fromLabel,
    required this.selectedFrom,
    required this.fromWallets,
    required this.fromRequiredMessage,
    required this.onFromChanged,
    this.showTo = true,
    this.toLabel,
    this.selectedTo,
    this.toWallets = const [],
    this.toRequiredMessage,
    this.onToChanged,
    this.switchTooltip,
    this.onSwitch,
    this.loading = false,
    this.attachedDestination,
  });

  SwapWalletOption<T>? _find(List<SwapWalletOption<T>> list, T? value) {
    if (value == null) return null;
    for (final item in list) {
      if (item.value == value) return item;
    }
    return null;
  }

  Future<void> _pick(
    BuildContext context, {
    required String title,
    required List<SwapWalletOption<T>> options,
    required T? current,
    required ValueChanged<T> onPicked,
  }) async {
    final index = await showBullPickerItemsSheet<T>(
      context: context,
      title: title,
      value: current,
      items: [
        for (final wallet in options)
          BullPickerItem<T>(
            value: wallet.value,
            label: wallet.label,
            subtitle: wallet.balance,
            leading: BullWalletBadge(kind: wallet.badge, size: 28),
          ),
      ],
    );
    if (index == null || !context.mounted) return;
    onPicked(options[index].value);
  }

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    final sourceLabel = fromLabel ?? copy.sendFrom;
    final fromOption = _find(fromWallets, selectedFrom);
    final destinationLabel = showTo ? (toLabel ?? copy.sendTo) : null;
    final onDestinationChanged = onToChanged;
    final toOption = destinationLabel == null
        ? null
        : _find(toWallets, selectedTo);
    final attached = attachedDestination;

    return FormField<void>(
      key: ValueKey((
        fromOption?.value,
        toOption?.value,
        destinationLabel,
        attached != null,
      )),
      validator: (_) {
        if (fromOption == null) return fromRequiredMessage;
        if (destinationLabel != null && toOption == null) {
          return toRequiredMessage;
        }
        return null;
      },
      builder: (field) {
        final card = BullTransferPairCard(
          loading: loading,
          attachBottom: attached != null,
          errorText: field.errorText,
          from: BullTransferParty(
            directionLabel: sourceLabel,
            name: fromOption?.label,
            balance: fromOption?.balance,
            badge: fromOption?.badge,
            placeholder: fromRequiredMessage,
            onTap: fromWallets.isEmpty
                ? null
                : () => _pick(
                    context,
                    title: sourceLabel,
                    options: fromWallets,
                    current: selectedFrom,
                    onPicked: onFromChanged,
                  ),
          ),
          to: destinationLabel == null
              ? null
              : BullTransferParty(
                  directionLabel: destinationLabel,
                  name: toOption?.label,
                  balance: toOption?.balance,
                  badge: toOption?.badge,
                  placeholder: toRequiredMessage,
                  onTap: onDestinationChanged == null || toWallets.isEmpty
                      ? null
                      : () => _pick(
                          context,
                          title: destinationLabel,
                          options: toWallets,
                          current: selectedTo,
                          onPicked: onDestinationChanged,
                        ),
                ),
          switchTooltip: switchTooltip,
          onSwitch: onSwitch,
        );
        if (attached == null) return card;
        final error = field.errorText;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            card,
            attached,
            if (error != null) ...[
              const Gap(BullSpacing.xxs),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: BullSpacing.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: context.bull.error,
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class SwapAmountField extends StatefulWidget {
  final BitcoinUnit canonicalUnit;
  final String inputText;
  final FocusNode? focusNode;
  final bool readOnly;
  final String? defaultCurrencyCode;
  final bool isLiquid;
  final bool isMax;
  final bool maxLoading;
  final BigInt? maxAmountSat;
  final List<SwapCurrencyQuote> currencies;
  final bool quotesLoading;
  final ValueChanged<BullAmountInputValue> onEntryChanged;
  final String? error;

  const SwapAmountField({
    super.key,
    required this.canonicalUnit,
    required this.inputText,
    this.focusNode,
    required this.readOnly,
    required this.defaultCurrencyCode,
    required this.isLiquid,
    required this.isMax,
    required this.maxLoading,
    required this.maxAmountSat,
    required this.currencies,
    this.quotesLoading = false,
    required this.onEntryChanged,
    this.error,
  });

  @override
  State<SwapAmountField> createState() => _SwapAmountFieldState();
}

class _SwapAmountFieldState extends State<SwapAmountField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.inputText,
  );

  @override
  void didUpdateWidget(SwapAmountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.inputText != _controller.text) {
      _controller.text = widget.inputText;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BullAmountInput(
    hero: true,
    canonicalUnit: widget.canonicalUnit,
    amountController: _controller,
    focusNode: widget.focusNode,
    readOnly: widget.readOnly,
    defaultCurrencyCode: widget.defaultCurrencyCode,
    isLiquid: widget.isLiquid,
    isMax: widget.isMax,
    maxLoading: widget.maxLoading,
    maxAmountSat: widget.maxAmountSat,
    currencies: [
      for (final quote in widget.currencies)
        BullAmountCurrency(
          code: quote.code,
          decimals: quote.decimals,
          price: quote.price,
          priceAt: quote.priceAt,
          loading: widget.quotesLoading,
        ),
    ],
    onEntryChanged: widget.onEntryChanged,
    error: widget.error,
  );
}

class SwapAvailableBalance extends StatelessWidget {
  final String label;
  final String balance;
  final String? maxLabel;
  final VoidCallback? onMax;

  const SwapAvailableBalance({
    super.key,
    required this.label,
    required this.balance,
    this.maxLabel,
    required this.onMax,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final caption = context.bullType.caption;
    final muted = caption.copyWith(color: colors.textMuted);
    final max = maxLabel;

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: BullSpacing.xxs,
      children: [
        Text(label, style: muted),
        Text(
          balance,
          style: muted.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (max != null && max.isNotEmpty) ...[
          ExcludeSemantics(child: Text('·', style: muted)),
          BullInlineTextButton(
            onPressed: onMax,
            child: Text(
              max,
              style: caption.copyWith(
                fontWeight: FontWeight.w700,
                color: onMax == null ? colors.textMuted : colors.primaryText,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SwapToggle extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SwapToggle({required this.label, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final disabled = onChanged == null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: ExcludeSemantics(
            child: Text(
              label,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
                color: disabled ? context.bull.textMuted : context.bull.text,
              ),
            ),
          ),
        ),
        const Gap(BullSpacing.sm),
        BullSwitch(value: value, semanticLabel: label, onChanged: onChanged),
      ],
    );
  }
}
