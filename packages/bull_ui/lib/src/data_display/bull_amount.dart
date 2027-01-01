import 'package:bull_ui/src/theme/bull_typography.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import 'bull_amount_hero.dart';
import 'bull_amount_scope.dart';
import 'bull_amount_text.dart';
import 'bull_transaction_format.dart';

/// A signed Bitcoin display: magnitude remains a nonnegative domain value.
/// A local denomination belongs only to this mounted element.
class BullAmount extends StatefulWidget {
  const BullAmount({
    super.key,
    required this.magnitude,
    this.isNegative = false,
    this.interactive = true,
    this.overrideHideAmounts = false,
    this.forceHideAmounts = false,
    this.style,
    this.color,
    this.textAlign,
  }) : _inline = false,
       showPositiveSign = false,
       contentBuilder = null,
       _heroSign = null,
       fiatEquivalent = null,
       qualifier = null;

  /// Displays a signed number of satoshis without losing its magnitude.
  BullAmount.signedSats(
    int sats, {
    super.key,
    this.interactive = true,
    this.overrideHideAmounts = false,
    this.forceHideAmounts = false,
    this.style,
    this.color,
    this.textAlign,
    this.contentBuilder,
    this.showPositiveSign = false,
  }) : _inline = false,
       magnitude = Sats(BigInt.from(sats).abs()),
       isNegative = sats.isNegative,
       _heroSign = null,
       fiatEquivalent = null,
       qualifier = null;

  /// The Status caption, retaining the app's amount privacy and local unit.
  const BullAmount.statusHero({
    super.key,
    required this.magnitude,
    required BullAmountSign sign,
    this.fiatEquivalent,
    this.qualifier,
  }) : _inline = false,
       showPositiveSign = false,
       contentBuilder = null,
       _heroSign = sign,
       isNegative = false,
       interactive = true,
       overrideHideAmounts = false,
       forceHideAmounts = false,
       style = null,
       color = null,
       textAlign = TextAlign.start;

  /// An amount that is part of a sentence and keeps the sentence's type.
  const BullAmount.inline({super.key, required this.magnitude, this.style})
    : _inline = true,
      interactive = false,
      isNegative = false,
      showPositiveSign = false,
      overrideHideAmounts = false,
      forceHideAmounts = false,
      textAlign = null,
      color = null,
      contentBuilder = null,
      _heroSign = null,
      fiatEquivalent = null,
      qualifier = null;

  final bool _inline;
  final Sats magnitude;
  final bool isNegative;
  final bool showPositiveSign;
  final bool interactive;
  final bool overrideHideAmounts;
  final bool forceHideAmounts;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  final BullAmountSign? _heroSign;
  final String? fiatEquivalent;
  final String? qualifier;
  final Widget Function(BuildContext, BitcoinUnit, bool hidden)? contentBuilder;
  @override
  State<BullAmount> createState() => _BullAmountState();
}

class _BullAmountState extends State<BullAmount> {
  BitcoinUnit? _override;
  BitcoinUnit? _defaultUnit;
  int? _generation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = BullAmountScope.maybeOf(context);
    final unit = scope?.snapshot.unit;
    final generation = scope?.generation;
    if (unit != _defaultUnit || generation != _generation) _override = null;
    _defaultUnit = unit;
    _generation = generation;
  }

  String _formatMagnitude(BitcoinUnit unit, NumberFormat format) {
    final symbols = format.symbols;
    final String value;
    if (unit == BitcoinUnit.sats) {
      value = widget.magnitude.value.toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => symbols.GROUP_SEP,
      );
    } else {
      var btc = widget.magnitude.toBitcoinText(unit);
      if (widget.magnitude.value > BigInt.zero &&
          widget.magnitude.value < BigInt.from(10000000)) {
        final parts = btc.split('.');
        final fraction = parts.length > 1 ? parts[1] : '';
        btc = '${parts[0]}.${fraction.padRight(8, '0')}';
      }
      value = btc.replaceFirst('.', symbols.DECIMAL_SEP);
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final scope = BullAmountScope.maybeOf(context);
    final localUnit = BullAmountLocalUnitScope.maybeOf(context);
    final snapshot = scope?.snapshot;
    final unit =
        localUnit?.unit ?? _override ?? snapshot?.unit ?? BitcoinUnit.btc;
    final l10n = BullUiLocalizations.of(context);
    final hidden =
        widget.forceHideAmounts ||
        snapshot == null ||
        !snapshot.isReady ||
        (snapshot.hideAmounts && !widget.overrideHideAmounts);
    final locale = Localizations.localeOf(context).toString();
    final format = NumberFormat.decimalPattern(locale);
    final magnitude = hidden
        ? l10n.amountHidden
        : _formatMagnitude(unit, format);
    void changeUnit() {
      final next = unit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc;
      if (localUnit != null) {
        localUnit.setUnit(next);
      } else {
        setState(() {
          _override = next;
        });
      }
    }

    final onUnitTap = snapshot?.isReady == true ? changeUnit : null;
    if (widget._heroSign case final sign?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          BullAmountHero(
            compact: true,
            amount: magnitude,
            unit: unit.code.toUpperCase(),
            sign: hidden ? BullAmountSign.none : sign,
            fiat: hidden ? null : widget.fiatEquivalent,
            onUnitTap: onUnitTap,
            unitTooltip: unit == BitcoinUnit.sats
                ? l10n.amountSwitchToBtc
                : l10n.amountSwitchToSats,
          ),
          if (widget.qualifier case final qualifier?)
            Text(
              qualifier,
              style: context.bullType.body.copyWith(
                color: context.bull.textMuted,
              ),
            ),
        ],
      );
    }
    final sign = hidden || widget.magnitude.value == BigInt.zero
        ? BullAmountSign.none
        : widget.isNegative
        ? BullAmountSign.debit
        : widget.showPositiveSign
        ? BullAmountSign.credit
        : BullAmountSign.none;
    final text = bullSignedAmount(
      '$magnitude ${unit.code}',
      sign,
      locale: locale,
    );
    if (!widget.interactive) {
      final content = widget.contentBuilder?.call(context, unit, hidden);
      if (content != null) return content;
      if (!hidden && !widget._inline) {
        return BullAmountText(
          amount: bullSignedAmount(magnitude, sign, locale: locale),
          unit: unit.code,
          style: widget.style,
          color: widget.color,
          textAlign: widget.textAlign,
          semanticsLabel: text,
        );
      }
      return Text(
        text,
        style: widget.style?.copyWith(color: widget.color),
        textAlign: widget.textAlign,
      );
    }
    return BullAmountUnitToggle(
      text: text,
      semanticValue: hidden ? l10n.amountHiddenSemantics : null,
      unit: unit,
      style: widget.style,
      color: widget.color,
      textAlign: widget.textAlign,
      onPressed: onUnitTap,
      child:
          widget.contentBuilder?.call(context, unit, hidden) ??
          (hidden
              ? null
              : BullAmountText(
                  amount: bullSignedAmount(magnitude, sign, locale: locale),
                  unit: unit.code,
                  style:
                      widget.style ??
                      context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                  color: widget.color,
                  textAlign: widget.textAlign,
                  semanticsLabel: text,
                )),
    );
  }
}

/// Shared gestures and accessible unit control for display and editable input.
class BullAmountUnitToggle extends StatefulWidget {
  const BullAmountUnitToggle({
    super.key,
    required this.text,
    required this.unit,
    required this.onPressed,
    this.semanticValue,
    this.style,
    this.color,
    this.textAlign,
    this.child,
  });

  final String text;
  final BitcoinUnit unit;
  final VoidCallback? onPressed;
  final String? semanticValue;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;
  final Widget? child;

  @override
  State<BullAmountUnitToggle> createState() => _BullAmountUnitToggleState();
}

class _BullAmountUnitToggleState extends State<BullAmountUnitToggle> {
  void _tap() {
    final before = widget.semanticValue ?? widget.text;
    widget.onPressed?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final after = widget.semanticValue ?? widget.text;
      if (after == before) return;
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          after,
          Directionality.of(context),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = BullUiLocalizations.of(context);
    final scope = BullAmountScope.maybeOf(context);
    final ready = scope?.snapshot.isReady == true;
    final VoidCallback? globalAction = ready && scope != null
        ? () => unawaited(scope.changeDefaultUnit(widget.unit))
        : null;
    final style =
        (widget.style ??
                context.bullType.body.copyWith(fontWeight: FontWeight.w500))
            .copyWith(color: widget.color);
    return Semantics(
      container: true,
      button: true,
      enabled: widget.onPressed != null || globalAction != null,
      liveRegion: false,
      label: widget.unit == BitcoinUnit.sats
          ? l10n.amountSwitchToBtc
          : l10n.amountSwitchToSats,
      value: widget.semanticValue ?? widget.text,
      onTap: widget.onPressed == null ? null : _tap,
      onLongPress: globalAction,
      customSemanticsActions: globalAction == null
          ? null
          : {
              CustomSemanticsAction(label: l10n.amountChangeDefaultEverywhere):
                  globalAction,
            },
      excludeSemantics: true,
      child: Tooltip(
        message: l10n.amountGesturesHint,
        triggerMode: TooltipTriggerMode.manual,
        excludeFromSemantics: true,
        child: TextButton(
          onPressed: widget.onPressed == null ? null : _tap,
          onLongPress: globalAction,
          style: TextButton.styleFrom(
            minimumSize: const Size(BullSpacing.xxl, BullSpacing.xxl),
            padding: EdgeInsets.zero,
            foregroundColor: widget.color ?? style.color,
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
          ),
          child:
              widget.child ??
              Text(widget.text, style: style, textAlign: widget.textAlign),
        ),
      ),
    );
  }
}
