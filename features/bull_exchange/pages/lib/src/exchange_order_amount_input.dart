import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show TextRange, TextSelection;
import 'package:material_ui/material_ui.dart' show DecoratedBox;

import '../generated/l10n/exchange_localizations.dart';

/// The amount control can watch an external field or own its local text.
final class ExchangeOrderAmountInput extends StatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// Committed draft text when the input owns its controller.
  final String draftText;
  final String code;
  final int decimals;
  final String? equivalent;

  /// Keeps [equivalent]'s line from the start, so the amount never moves
  /// when the rate (and with it the line) arrives; a shimmer fills it while
  /// [equivalentLoading].
  final bool reserveEquivalent;
  final bool equivalentLoading;
  final String? alternateCode;
  final VoidCallback? onFlip;
  final VoidCallback? onCurrencyTap;
  final ValueChanged<String>? onTyped;
  final bool error;

  /// Shows the amount without letting it be typed.
  final bool readOnly;

  const ExchangeOrderAmountInput({
    this.controller,
    this.focusNode,
    this.draftText = '',
    required this.code,
    required this.decimals,
    this.equivalent,
    this.reserveEquivalent = false,
    this.equivalentLoading = false,
    this.alternateCode,
    this.onFlip,
    this.onCurrencyTap,
    this.onTyped,
    this.error = false,
    this.readOnly = false,
    super.key,
  });

  @override
  State<ExchangeOrderAmountInput> createState() =>
      _ExchangeOrderAmountInputState();
}

final class _ExchangeOrderAmountInputState
    extends State<ExchangeOrderAmountInput> {
  TextEditingController? _owned;

  TextEditingController _controller() {
    final existing = _owned;
    if (existing != null) return existing;
    final created = TextEditingController(text: widget.draftText);
    created.addListener(_changed);
    return _owned = created;
  }

  void _changed() {
    final text = _owned?.text;
    if (text != null && text != widget.draftText) widget.onTyped?.call(text);
  }

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ExchangeOrderAmountInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final owned = _owned;
    final draft = widget.draftText;
    if (widget.controller != null || owned == null || owned.text == draft) {
      return;
    }
    // The draft owner may have rejected an edit without changing its text.
    final value = owned.value;
    final selection = value.selection;
    owned.value = value.copyWith(
      text: draft,
      selection: selection.isValid
          ? selection.copyWith(
              baseOffset: selection.baseOffset.clamp(0, draft.length),
              extentOffset: selection.extentOffset.clamp(0, draft.length),
            )
          : TextSelection.collapsed(offset: draft.length),
      composing: TextRange.empty,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final alternate = widget.alternateCode;
    final currencyTap = widget.onCurrencyTap;
    final controller = widget.controller;
    return BullHeroAmountField(
      controller: controller ?? _controller(),
      focusNode: widget.focusNode,
      code: widget.code,
      decimals: widget.decimals,
      equivalent: widget.equivalent,
      reserveEquivalent: widget.reserveEquivalent,
      equivalentLoading: widget.equivalentLoading,
      flipLabel: alternate == null
          ? null
          : loc.exchangeAmountSwitchUnit(alternate),
      onFlip: widget.onFlip,
      semanticsLabel: loc.buyEnterAmount,
      error: widget.error,
      readOnly:
          widget.readOnly || (controller == null && widget.onTyped == null),
      onCodeTap: currencyTap,
      codeTooltip: currencyTap == null ? null : loc.dcaChooseCurrency,
    );
  }
}

enum ExchangeOrderBalanceRole { payWith, from, receiveIn, sendTo }

final class ExchangeOrderBalanceChoice<T> extends StatelessWidget {
  final ExchangeOrderBalanceRole role;
  final T? value;
  final List<
    ({
      T value,
      String label,
      String? subtitle,
      Widget? leading,
      bool dividerBefore,
    })
  >
  choices;
  final ValueChanged<T>? onChanged;
  final String? hint;
  final bool segmentWhenFew;

  const ExchangeOrderBalanceChoice({
    required this.role,
    required this.value,
    required this.choices,
    this.onChanged,
    this.hint,
    this.segmentWhenFew = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final choiceCallback = onChanged;
    final label = switch (role) {
      ExchangeOrderBalanceRole.payWith => loc.exchangePayWith,
      ExchangeOrderBalanceRole.from => loc.exchangeSellFrom,
      ExchangeOrderBalanceRole.receiveIn => loc.exchangeGetPaidIn,
      ExchangeOrderBalanceRole.sendTo => loc.exchangeSendTo,
    };
    final selectedIndex = choices.indexWhere((choice) => choice.value == value);
    final selected = selectedIndex < 0 ? null : choices[selectedIndex];
    final displayLabel = switch (selected?.subtitle) {
      final sub? when sub.isNotEmpty => '$label · $sub',
      _ => label,
    };
    if (choices.length == 1 && selected != null) {
      return _ExchangeBalanceDetailRow(
        label: displayLabel,
        value: selected.label,
        leading: selected.leading,
      );
    }
    if (segmentWhenFew && choices.length >= 2 && choices.length <= 4) {
      final items = {for (final (index, _) in choices.indexed) '$index'};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullSectionHeader(title: label),
          BullSegmented(
            items: items,
            initialValue: selectedIndex < 0 ? null : '$selectedIndex',
            allowEmptySelection: selectedIndex < 0,
            disabledItems: choiceCallback == null ? items : const {},
            controlled: choiceCallback == null,
            outlined: true,
            fitLabels: true,
            labelBuilder: (item) => choices[int.parse(item)].label,
            onSelected: (item) =>
                choiceCallback?.call(choices[int.parse(item)].value),
          ),
        ],
      );
    }
    return BullDropdown<T>(
      label: displayLabel,
      sheetTitle: role == ExchangeOrderBalanceRole.sendTo
          ? loc.exchangeSendBitcoinTo
          : label,
      value: value,
      hint: hint,
      items: [
        for (final choice in choices)
          BullPickerItem(
            value: choice.value,
            label: choice.label,
            subtitle: choice.subtitle,
            leading: choice.leading,
            dividerBefore: choice.dividerBefore,
          ),
      ],
      onChanged: choiceCallback,
    );
  }
}

final class _ExchangeBalanceDetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Widget? leading;

  const _ExchangeBalanceDetailRow({
    required this.label,
    required this.value,
    this.leading,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: value,
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.bull.outlineVariant)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
          child: Row(
            children: [
              if (leading case final icon?) ...[
                SizedBox.square(
                  dimension: BullSpacing.xl,
                  child: Center(child: icon),
                ),
                const Gap(BullSpacing.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: context.bullType.caption.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: context.bull.text,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
