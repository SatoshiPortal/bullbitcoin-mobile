import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../buttons/bull_flip_button.dart';
import '../data_display/offset_underline.dart';
import '../layout/known_intrinsic_height.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import '../feedback/bull_shimmer.dart';
import 'bull_amount_input_formatter.dart';

/// An amount typed in one currency or unit, as the hero of its screen
/// (prototype `.amt`): the number in the middle, its [code] beside it in muted
/// ink, an optional [equivalent] line under it and the flip on the right edge.
///
/// Unlike `BullAmountInput`, it holds no price or conversion: the caller owns
/// the unit, what the flip does and the equivalent it shows, which suits an
/// amount priced by a quote, such as an exchange order.
class BullHeroAmountField extends StatelessWidget {
  const BullHeroAmountField({
    super.key,
    required this.controller,
    required this.code,
    required this.decimals,
    this.focusNode,
    this.equivalent,
    this.reserveEquivalent = false,
    this.equivalentLoading = false,
    this.flipLabel,
    this.onFlip,
    this.validator,
    this.semanticsLabel,
    this.readOnly = false,
    this.error = false,
    this.onCodeTap,
    this.codeTooltip,
  }) : assert(onCodeTap == null || codeTooltip != null);

  final TextEditingController controller;
  final FocusNode? focusNode;

  /// Makes [code] a dotted-underlined button, such as the currency that
  /// opens the balances (prototype `ex-dca-amount`).
  final VoidCallback? onCodeTap;

  /// What tapping [code] does, read by assistive technology.
  final String? codeTooltip;

  /// Turns the number red, for an amount the step refuses; the reason goes
  /// under it.
  final bool error;

  /// The currency or unit the amount is typed in, such as `USD` or `sats`.
  final String code;

  /// The most decimals [code] takes.
  final int decimals;

  /// The amount in the other unit, such as `≈ 55,919 sats`.
  final String? equivalent;

  /// Keeps the [equivalent] line's height while it has no text, so the
  /// amount does not move when the line appears (a rate arriving).
  final bool reserveEquivalent;

  /// Shows a shimmer in the [equivalent] line while it is being worked out.
  final bool equivalentLoading;

  /// What the flip switches to, read by assistive technology.
  final String? flipLabel;

  /// Null hides the flip.
  final VoidCallback? onFlip;

  /// Runs in an enclosing `Form`; its message shows under the amount.
  final FormFieldValidator<String>? validator;

  /// Names the field for assistive technology.
  final String? semanticsLabel;

  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final flip = onFlip;
    final number = _Number(
      controller: controller,
      focusNode: focusNode,
      code: code,
      decimals: decimals,
      validator: validator,
      semanticsLabel: semanticsLabel,
      readOnly: readOnly,
      error: error,
      onCodeTap: onCodeTap,
      codeTooltip: codeTooltip,
    );
    final line = equivalent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            // The number keeps the middle; the flip sits on the right edge.
            const SizedBox(width: BullSpacing.xxl),
            Expanded(child: number),
            SizedBox(
              width: BullSpacing.xxl,
              child: flip == null
                  ? null
                  : Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: BullFlipButton(
                        label: flipLabel ?? '',
                        onPressed: flip,
                      ),
                    ),
            ),
          ],
        ),
        if (line != null && line.isNotEmpty) ...[
          const SizedBox(height: BullSpacing.xxs),
          Text(
            line,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ] else if (reserveEquivalent || equivalentLoading) ...[
          const SizedBox(height: BullSpacing.xxs),
          // The line's own height, empty or shimmering, so nothing below
          // moves once its text arrives.
          Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: Text(
                  ' ',
                  style: context.bullType.body.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ),
              if (equivalentLoading)
                const ExcludeSemantics(
                  child: BullShimmerLine(width: 96, padding: EdgeInsets.zero),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Number extends StatefulWidget {
  const _Number({
    required this.controller,
    required this.focusNode,
    required this.code,
    required this.decimals,
    required this.validator,
    required this.semanticsLabel,
    required this.readOnly,
    required this.error,
    required this.onCodeTap,
    required this.codeTooltip,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String code;
  final int decimals;
  final FormFieldValidator<String>? validator;
  final String? semanticsLabel;
  final bool readOnly;
  final bool error;
  final VoidCallback? onCodeTap;
  final String? codeTooltip;

  @override
  State<_Number> createState() => _NumberState();
}

class _NumberState extends State<_Number> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(_Number oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  /// A longer number shrinks the type.
  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final hint = NumberFormat.decimalPatternDigits(
      decimalDigits: widget.decimals,
    ).format(0);
    // The LayoutBuilder below cannot answer intrinsic size queries, which
    // BullScrollableColumn asks: report the unshrunk row's height instead.
    final lineStyle = context.bullType.heroAmount;
    double lineHeight(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final measured = painter.height;
      painter.dispose();
      return measured;
    }

    final codeHeight =
        lineHeight(widget.code, context.bullType.heroUnit(lineStyle)) +
        (widget.onCodeTap == null ? 0 : 2 * BullSpacing.sm);
    return KnownIntrinsicHeight(
      height: math.max(lineHeight(hint, lineStyle), codeHeight),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final base = context.bullType.heroAmount.copyWith(
            color: widget.error ? context.bull.error : context.bull.text,
          );
          final scaler = MediaQuery.textScalerOf(context);
          double width(String text, TextStyle style) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: scaler,
            )..layout();
            final measured = painter.width;
            painter.dispose();
            return measured;
          }

          final shown = widget.controller.text.isEmpty
              ? hint
              : widget.controller.text;
          final unitStyle = context.bullType
              .heroUnit(base)
              .copyWith(color: context.bull.textMuted);
          // The cursor and its margin, then the gap before the unit.
          const caretMargin = 3.0;
          final needed =
              width(shown, base) +
              width(widget.code, unitStyle) +
              BullSpacing.xs +
              caretMargin;
          final scale = constraints.maxWidth.isFinite && needed > 0
              ? math.min(1.0, constraints.maxWidth / needed)
              : 1.0;
          final size = base.fontSize;
          final style = size == null
              ? base
              : base.copyWith(fontSize: size * scale);
          final unit = context.bullType
              .heroUnit(style)
              .copyWith(color: context.bull.textMuted);
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: IntrinsicWidth(
                  child: Semantics(
                    label: widget.semanticsLabel,
                    child: TextFormField(
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      readOnly: widget.readOnly,
                      validator: widget.validator,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        BullAmountInputFormatter(
                          widget.code,
                          maxDecimals: widget.decimals,
                        ),
                      ],
                      style: style,
                      cursorColor: context.bull.primary,
                      decoration: InputDecoration(
                        isCollapsed: true,
                        // The hero is bare text: no theme fill or outline.
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        // Only while empty: the field sizes to its widest
                        // text, so a hint behind "20" would push the code away
                        // as if "0.00" were typed.
                        hintText: widget.controller.text.isEmpty ? hint : null,
                        hintStyle: style.copyWith(
                          color: context.bull.textMuted,
                          fontStyle: FontStyle.normal,
                        ),
                        errorStyle: context.bullType.body.copyWith(
                          color: context.bull.error,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // RenderEditable reserves the caret inset for digits, but not
              // for the decorator's hint.
              SizedBox(
                width:
                    BullSpacing.xs +
                    (widget.controller.text.isEmpty ? caretMargin : 0),
              ),
              switch (widget.onCodeTap) {
                null => Text(widget.code, style: unit),
                final tap => Semantics(
                  button: true,
                  label: widget.codeTooltip,
                  excludeSemantics: true,
                  onTap: tap,
                  child: Tooltip(
                    message: widget.codeTooltip ?? widget.code,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: tap,
                      child: Padding(
                        // Grows the tap target without moving the baseline.
                        padding: const EdgeInsets.symmetric(
                          vertical: BullSpacing.sm,
                        ),
                        child: OffsetUnderline(
                          text: widget.code,
                          style: unit,
                          color: context.bull.textMuted,
                          dotted: true,
                        ),
                      ),
                    ),
                  ),
                ),
              },
            ],
          );
        },
      ),
    );
  }
}
