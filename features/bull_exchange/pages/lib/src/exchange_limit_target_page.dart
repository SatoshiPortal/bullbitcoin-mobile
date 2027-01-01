import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show IconButton, Icons, Slider;
import 'package:primitives/primitives.dart' show FormatAmount;

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_limit_intro_page.dart';
import 'exchange_order_amount_input.dart';

/// The target price before choosing a destination and order amount.
final class ExchangeLimitTargetPage<T> extends StatefulWidget {
  final String currencyCode;
  final double price;
  final double indexPrice;
  final double discount;
  final T currency;
  final List<({T value, String label})> choices;
  final bool busy;
  final Widget? problem;
  final ValueChanged<String>? onPriceTyped;
  final ValueChanged<double>? onDiscountChanged;
  final ValueChanged<T>? onCurrencyChanged;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const ExchangeLimitTargetPage({
    required this.currencyCode,
    required this.price,
    required this.indexPrice,
    required this.discount,
    required this.currency,
    required this.choices,
    this.busy = false,
    this.problem,
    this.onPriceTyped,
    this.onDiscountChanged,
    this.onCurrencyChanged,
    required this.onBack,
    this.onContinue,
    super.key,
  });

  @override
  State<ExchangeLimitTargetPage<T>> createState() =>
      _ExchangeLimitTargetPageState<T>();
}

final class _ExchangeLimitTargetPageState<T>
    extends State<ExchangeLimitTargetPage<T>> {
  final _price = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _price.addListener(_typedPrice);
  }

  @override
  void dispose() {
    _price.removeListener(_typedPrice);
    _price.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typedPrice() {
    if (_focus.hasFocus) widget.onPriceTyped?.call(_price.text);
  }

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final code = widget.currencyCode;
    if (!_focus.hasFocus) {
      final text = widget.price.toStringAsFixed(2);
      if (_price.text != text) _price.text = text;
    }
    return ExchangeLimitStepPage(
      onBack: widget.onBack,
      title: loc.limitOrdersTargetPrice,
      busy: widget.busy,
      bottom: [
        BullButton.primary(
          label: loc.continueButton,
          uppercase: true,
          onPressed: widget.busy ? null : widget.onContinue,
        ),
      ],
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.page,
          vertical: BullSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullSectionHeader(title: loc.limitOrdersTargetTitle),
            const Gap(BullSpacing.sm),
            BullHeroAmountField(
              controller: _price,
              focusNode: _focus,
              code: code,
              decimals: 2,
              readOnly: widget.busy || widget.onPriceTyped == null,
              semanticsLabel: loc.limitOrdersTargetPrice,
              equivalent: loc.limitOrdersNow(
                FormatAmount.fiat(widget.indexPrice, code),
              ),
            ),
            const Gap(BullSpacing.xl),
            _DiscountControl(
              discount: widget.discount,
              onChanged: widget.busy ? null : widget.onDiscountChanged,
            ),
            const Gap(BullSpacing.md),
            ExchangeOrderBalanceChoice<T>(
              role: ExchangeOrderBalanceRole.payWith,
              segmentWhenFew: true,
              value: widget.currency,
              choices: [
                for (final choice in widget.choices)
                  (
                    value: choice.value,
                    label: choice.label,
                    subtitle: null,
                    leading: null,
                    dividerBefore: false,
                  ),
              ],
              onChanged: widget.busy ? null : widget.onCurrencyChanged,
            ),
            ?widget.problem,
            const Gap(BullSpacing.sm),
            Text(
              loc.limitOrdersTargetCaption,
              style: context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _DiscountControl extends StatelessWidget {
  static const _min = 1.0;
  static const _max = 30.0;
  static const _step = 0.5;

  final double discount;
  final ValueChanged<double>? onChanged;

  const _DiscountControl({required this.discount, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final percent = '${discount.toStringAsFixed(1)}%';
    final shown = discount.clamp(_min, _max).toDouble();
    final muted = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    Widget step(String tooltip, IconData icon, double? next) =>
        IconButton.outlined(
          tooltip: tooltip,
          onPressed: next == null
              ? null
              : switch (onChanged) {
                  final changed? => () => changed(next),
                  null => null,
                },
          icon: BullIcon(icon, size: 20),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            step(
              loc.limitOrdersDiscountLess,
              Icons.remove,
              discount - _step >= _min ? discount - _step : null,
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  children: [
                    Text(percent, style: context.bullType.compactHeading),
                    Text(
                      loc.limitOrdersDiscount,
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  ],
                ),
              ),
            ),
            step(
              loc.limitOrdersDiscountMore,
              BullIcons.add,
              discount + _step <= _max ? discount + _step : null,
            ),
          ],
        ),
        const Gap(BullSpacing.md),
        Slider(
          min: _min,
          max: _max,
          divisions: ((_max - _min) / _step).round(),
          label: percent,
          value: shown,
          onChanged: onChanged,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final mark in ['1%', '10%', '20%', '30%'])
                  Text(mark, style: muted),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
