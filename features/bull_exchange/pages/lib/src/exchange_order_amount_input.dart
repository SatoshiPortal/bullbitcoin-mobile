import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// The amount control can watch an external field or own its local text.
final class ExchangeOrderAmountInput extends StatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String initialText;
  final String code;
  final int decimals;
  final String? equivalent;
  final String? alternateCode;
  final VoidCallback? onFlip;
  final VoidCallback? onCurrencyTap;
  final ValueChanged<String>? onTyped;
  final bool error;

  const ExchangeOrderAmountInput({
    this.controller,
    this.focusNode,
    this.initialText = '',
    required this.code,
    required this.decimals,
    this.equivalent,
    this.alternateCode,
    this.onFlip,
    this.onCurrencyTap,
    this.onTyped,
    this.error = false,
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
    final created = TextEditingController(text: widget.initialText);
    created.addListener(_changed);
    return _owned = created;
  }

  void _changed() {
    final text = _owned?.text;
    if (text != null && text != widget.initialText) widget.onTyped?.call(text);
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
    if (owned != null &&
        widget.initialText != oldWidget.initialText &&
        owned.text != widget.initialText) {
      owned.text = widget.initialText;
    }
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
      flipLabel: alternate == null
          ? null
          : loc.exchangeAmountSwitchUnit(alternate),
      onFlip: widget.onFlip,
      semanticsLabel: loc.buyEnterAmount,
      error: widget.error,
      readOnly: controller == null && widget.onTyped == null,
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
  final bool topDivider;

  const ExchangeOrderBalanceChoice({
    required this.role,
    required this.value,
    required this.choices,
    this.onChanged,
    this.hint,
    this.topDivider = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final caption = switch (role) {
      ExchangeOrderBalanceRole.payWith => loc.exchangePayWith,
      ExchangeOrderBalanceRole.from => loc.exchangeSellFrom,
      ExchangeOrderBalanceRole.receiveIn => loc.exchangeGetPaidIn,
      ExchangeOrderBalanceRole.sendTo => loc.exchangeSendTo,
    };
    return BullDropdown<T>(
      caption: caption,
      sheetTitle: role == ExchangeOrderBalanceRole.sendTo
          ? loc.exchangeSendBitcoinTo
          : caption,
      topDivider: topDivider,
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
      onChanged: onChanged,
    );
  }
}
