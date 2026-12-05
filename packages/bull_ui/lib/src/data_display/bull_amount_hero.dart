import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_pattern_colors.dart';
import '../theme/bull_surface_tone.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// The horizontal alignment of a [BullAmountHero].
enum BullAmountAlign { start, center }

/// The prototype's balance hero: a large amount, its unit, an optional fiat
/// value and a caller-owned status.
///
/// The amount uses the display role, the unit the title role and the fiat line
/// the body role, so the caller's type scale decides their sizes. A tappable
/// unit, fiat ticker or flip button stays a separate named button; otherwise
/// the label, amount and fiat are announced as one node.
class BullAmountHero extends StatelessWidget {
  /// Creates an amount hero.
  const BullAmountHero({
    super.key,
    required this.amount,
    required this.unit,
    this.fiat,
    this.fiatUnit,
    this.label,
    this.status,
    this.tone = BullSurfaceTone.paper,
    this.align = BullAmountAlign.start,
    this.placeholder = false,
    this.semanticLabel,
    this.onUnitTap,
    this.onFiatTap,
    this.onFlip,
    this.flipSemanticsLabel,
  });

  /// Diameter of the flip button, in logical px.
  static const double flipSize = 30;

  /// Minimum height of an interactive unit, ticker or flip target.
  static const double tapTarget = 48;

  /// The formatted amount, supplied by the caller.
  final String amount;

  /// The unit suffix next to the amount, supplied by the caller.
  final String unit;

  /// The optional fiat value, already formatted.
  final String? fiat;

  /// The optional fiat ticker, shown after [fiat].
  final String? fiatUnit;

  /// The optional uppercase eyebrow above the amount.
  final String? label;

  /// The optional status widget below the fiat line.
  final Widget? status;

  /// The ink this hero sits on.
  final BullSurfaceTone tone;

  /// The horizontal alignment of the text block.
  final BullAmountAlign align;

  /// Whether the amount is a placeholder, drawn in the rule colour.
  final bool placeholder;

  /// An optional announcement for the whole text block.
  final String? semanticLabel;

  /// Called when the unit is tapped, such as to toggle sats and BTC.
  final VoidCallback? onUnitTap;

  /// Called when the fiat ticker is tapped.
  final VoidCallback? onFiatTap;

  /// Called when the flip button is tapped.
  final VoidCallback? onFlip;

  /// The flip button's own announcement.
  ///
  /// The caller supplies it so a screen reader does not hear the unit pair.
  final String? flipSemanticsLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final inkSurface = tone == BullSurfaceTone.ink;
    final ink = inkSurface ? BullPatternInk.text : colors.text;
    final muted = inkSurface ? BullPatternInk.muted : colors.textMuted;
    final strongMuted = inkSurface
        ? BullPatternInk.strongMuted
        : colors.textMuted;
    final rule = inkSurface ? BullPatternInk.hairline : colors.border;
    final centered = align == BullAmountAlign.center;
    final cross = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    final label = this.label;
    final fiat = this.fiat;
    final fiatUnit = this.fiatUnit;
    final status = this.status;
    final onUnitTap = this.onUnitTap;
    final onFiatTap = this.onFiatTap;
    final onFlip = this.onFlip;

    final unitStyle = type.title.copyWith(
      color: strongMuted,
      decoration: onUnitTap == null ? null : TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: rule,
      decorationThickness: 2,
    );
    final tickerStyle = type.label.copyWith(
      fontWeight: FontWeight.w600,
      color: ink,
      decoration: onFiatTap == null ? null : TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: rule,
      decorationThickness: 1.5,
    );

    final unitText = Text(unit, maxLines: 1, style: unitStyle);
    final unitWidget = onUnitTap == null
        ? unitText
        : _tapTarget(
            label: unit,
            contentHeight: _lineHeight(type.title),
            onTap: onUnitTap,
            child: unitText,
          );

    final amountStyle = type.display.copyWith(color: placeholder ? rule : ink);
    final amountText = Text(
      amount,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: amountStyle,
    );
    final amountRow = centered
        ? _centeredAmountRow(
            context: context,
            amountText: amountText,
            amountStyle: amountStyle,
            unitWidget: unitWidget,
            unitStyle: unitStyle,
            unitGap: onUnitTap == null ? 0 : _tapGap(_lineHeight(type.title)),
          )
        : _startAmountRow(amountText, unitWidget);

    final textBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: cross,
      children: [
        if (label != null) ...[
          Text(
            label.toUpperCase(),
            textAlign: textAlign,
            style: type.caption.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: BullTypography.eyebrowLetterSpacing,
              color: muted,
            ),
          ),
          const SizedBox(height: 8),
        ],
        amountRow,
        if (fiat != null || onFlip != null) ...[
          const SizedBox(height: 2),
          Wrap(
            alignment: centered ? WrapAlignment.center : WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 2,
            children: [
              if (fiat != null)
                Text(
                  fiat,
                  textAlign: textAlign,
                  style: type.body.copyWith(color: muted),
                ),
              if (fiatUnit != null)
                onFiatTap == null
                    ? Text(' $fiatUnit', style: tickerStyle)
                    : _tapTarget(
                        label: fiatUnit,
                        contentHeight: _lineHeight(type.label),
                        onTap: onFiatTap,
                        child: Text(' $fiatUnit', style: tickerStyle),
                      ),
              if (onFlip != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: _tapTarget(
                    label:
                        flipSemanticsLabel ??
                        (fiatUnit == null ? unit : '$unit, $fiatUnit'),
                    contentHeight: flipSize,
                    onTap: onFlip,
                    child: Container(
                      width: flipSize,
                      height: flipSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: rule),
                      ),
                      child: Center(
                        child: RotatedBox(
                          quarterTurns: 1,
                          child: BullIcon(
                            BullIcons.swapHoriz,
                            size: flipSize / 2,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );

    final hasActions = onUnitTap != null || onFiatTap != null || onFlip != null;
    final fiatLine = fiat == null
        ? null
        : (fiatUnit == null ? fiat : '$fiat $fiatUnit');
    final announcement =
        semanticLabel ??
        [label, '$amount $unit', fiatLine].whereType<String>().join(', ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: cross,
      children: [
        if (hasActions)
          textBlock
        else
          Semantics(
            container: true,
            excludeSemantics: true,
            label: announcement,
            child: textBlock,
          ),
        if (status != null) ...[const SizedBox(height: 6), status],
      ],
    );
  }

  /// The line height a role's text occupies, used to centre a tap target.
  double _lineHeight(TextStyle style) =>
      (style.fontSize ?? 0) * (style.height ?? 1);

  /// The vertical padding that lifts [contentHeight] to a full tap target.
  double _tapGap(double contentHeight) {
    final gap = (tapTarget - contentHeight) / 2;
    return gap > 0 ? gap : 0;
  }

  /// The amount and its unit on one baseline, the amount shrinking first.
  Widget _startAmountRow(Widget amountText, Widget unitWidget) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Flexible(child: amountText),
      const SizedBox(width: 8),
      unitWidget,
    ],
  );

  /// The amount centred in the column with the unit 8 after its digits.
  ///
  /// The amount keeps the full width so its centre is the column's centre;
  /// a measured [TextPainter] places the unit on the amount's baseline.
  Widget _centeredAmountRow({
    required BuildContext context,
    required Widget amountText,
    required TextStyle amountStyle,
    required Widget unitWidget,
    required TextStyle unitStyle,
    required double unitGap,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) {
          return _startAmountRow(amountText, unitWidget);
        }
        final direction = Directionality.of(context);
        final scaler = MediaQuery.textScalerOf(context);
        final amountPainter = TextPainter(
          text: TextSpan(text: amount, style: amountStyle),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
          ellipsis: '\u2026',
        )..layout(maxWidth: constraints.maxWidth);
        final unitPainter = TextPainter(
          text: TextSpan(text: unit, style: unitStyle),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final amountBaseline = amountPainter.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        final unitBaseline = unitPainter.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        final maxLeft = constraints.maxWidth - unitPainter.width;
        final wantedLeft = (constraints.maxWidth + amountPainter.width) / 2 + 8;
        final wantedTop = amountBaseline - unitGap - unitBaseline;
        return Stack(
          children: [
            SizedBox(width: constraints.maxWidth, child: amountText),
            Positioned(
              left: wantedLeft < maxLeft ? wantedLeft : maxLeft,
              top: wantedTop > 0 ? wantedTop : 0,
              child: unitWidget,
            ),
          ],
        );
      },
    );
  }

  /// A named tap target at least [tapTarget] high, usable without a
  /// [Material] ancestor.
  Widget _tapTarget({
    required String label,
    required double contentHeight,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: _tapGap(contentHeight)),
          child: child,
        ),
      ),
    );
  }
}
