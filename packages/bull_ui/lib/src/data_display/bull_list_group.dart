import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_glyph.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

/// Minimum height density for [BullListRow]. Rows always grow when text scales.
enum BullListRowDensity {
  /// Compact row (48 dp minimum).
  compact,

  /// Standard row (60 dp minimum).
  standard,

  /// Tall row for rich leading glyphs or two-line options (68 dp minimum).
  tall,
}

/// Hairline-only vertical list container: no outer top or bottom rule, and a
/// 1 px [BullTheme.outlineVariant] divider strictly between items.
class BullListGroup extends StatelessWidget {
  const BullListGroup({
    super.key,
    required this.children,
    this.dividerIndent = 0,
    this.dividerColor,
  });

  /// Rows to render. Separated only between adjacent items.
  final List<Widget> children;

  /// Optional directional start indent for the internal dividers.
  final double dividerIndent;

  /// The dividers' colour; [BullTheme.outlineVariant] when null. Set it to
  /// match neighbouring rows that draw their own rule, such as wallet cards.
  final Color? dividerColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Divider(
              height: BullSizes.borderHairline,
              thickness: BullSizes.borderHairline,
              indent: dividerIndent,
              color: dividerColor ?? colors.outlineVariant,
            ),
          children[i],
        ],
      ],
    );
  }
}

/// Canonical Field Manual navigation, selection or toggle row.
///
/// Uses a minimum height rather than a fixed height so large text scales never
/// clip, uses directional padding for RTL, and never wraps an independent
/// [trailing] control inside [MergeSemantics] so assistive tech preserves each
/// action's own name and target.
class BullListRow extends StatelessWidget {
  const BullListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.icon,
    this.iconColor,
    this.titleColor,
    this.value,
    this.valueWidget,
    this.valueColor,
    this.valueCaption,
    this.trailing,
    this.showChevron,
    this.onTap,
    this.tapLabel,
    this.longPressAction,
    this.enabled = true,
    this.density = BullListRowDensity.standard,
    this.padding = const EdgeInsetsDirectional.symmetric(
      vertical: BullSpacing.sm,
    ),
  }) : assert(
         leading == null || icon == null,
         'Pass either leading or icon, not both',
       ),
       assert(longPressAction == null || (tapLabel != null && onTap != null));

  /// Primary row label.
  final String title;

  /// Optional supporting line rendered below [title].
  final String? subtitle;
  final Widget? subtitleWidget;

  /// Custom leading widget (e.g. an account icon or status badge).
  final Widget? leading;

  /// Convenience leading icon glyph.
  final IconData? icon;

  /// Colour override for [icon]. Defaults to [BullTheme.text].
  final Color? iconColor;

  /// Colour override for the primary label, for example a danger destination.
  final Color? titleColor;

  /// Optional right-aligned primary value.
  final String? value;
  final Widget? valueWidget;

  /// Colour override for [value]. Defaults to [BullTheme.text].
  final Color? valueColor;

  /// Optional right-aligned caption below [value].
  final String? valueCaption;

  /// Optional trailing control (e.g. a `BullSwitch`, badge or action button).
  /// When provided, no default chevron is painted unless [showChevron] is true.
  final Widget? trailing;

  /// Overrides automatic chevron visibility (defaults to `onTap != null && trailing == null`).
  final bool? showChevron;

  /// Row tap callback.
  final VoidCallback? onTap;

  /// Names a body action separate from the trailing control. The body and
  /// trailing control then have independent hit targets and semantics.
  final String? tapLabel;

  /// Optional named alternate action for the tappable body.
  final ({String label, VoidCallback onPressed})? longPressAction;

  /// Visual and interactive enabled state.
  final bool enabled;

  /// Minimum height density.
  final BullListRowDensity density;

  /// Internal row padding.
  final EdgeInsetsGeometry padding;

  double get _minHeight => switch (density) {
    BullListRowDensity.compact => BullSizes.rowCompact,
    BullListRowDensity.standard => BullSizes.row,
    BullListRowDensity.tall => BullSizes.rowTall,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final typography = context.bullType;
    final effectiveTap = enabled ? onTap : null;
    final displayChevron = showChevron ?? (onTap != null && trailing == null);

    final leadingWidget =
        leading ??
        (icon != null
            ? Icon(icon, size: 22, color: iconColor ?? colors.text)
            : null);

    final textBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: typography.body.copyWith(
            color: titleColor ?? colors.text,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitleWidget case final child?) ...[
          const Gap(2),
          DefaultTextStyle.merge(
            style: typography.caption.copyWith(color: colors.textMuted),
            child: child,
          ),
        ] else if (subtitle case final sub?) ...[
          const Gap(2),
          Text(
            sub,
            style: typography.caption.copyWith(color: colors.textMuted),
          ),
        ],
      ],
    );

    final valueStyle = typography.label.copyWith(
      color: valueColor ?? colors.text,
      fontWeight: FontWeight.w500,
    );
    final valueBlock =
        (valueWidget != null || value != null || valueCaption != null)
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (valueWidget case final child?)
                DefaultTextStyle.merge(
                  style: valueStyle,
                  textAlign: TextAlign.end,
                  child: child,
                )
              else if (value case final v?)
                Text(v, textAlign: TextAlign.end, style: valueStyle),
              if (valueCaption case final vc?) ...[
                const Gap(2),
                Text(
                  vc,
                  textAlign: TextAlign.end,
                  style: typography.caption.copyWith(color: colors.textMuted),
                ),
              ],
            ],
          )
        : null;

    Widget body = Row(
      children: [
        if (leadingWidget != null) ...[
          leadingWidget,
          const Gap(BullSpacing.sm + BullSpacing.xs),
        ],
        Expanded(child: textBlock),
      ],
    );
    final label = tapLabel;
    if (effectiveTap != null && label != null) {
      final longPress = longPressAction;
      body = Semantics(
        label: label,
        button: true,
        enabled: true,
        onTap: effectiveTap,
        onLongPress: longPress?.onPressed,
        onLongPressHint: longPress?.label,
        customSemanticsActions: longPress == null
            ? null
            : {
                CustomSemanticsAction(label: longPress.label):
                    longPress.onPressed,
              },
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            excludeFromSemantics: true,
            onTap: effectiveTap,
            onLongPress: longPress?.onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: body,
            ),
          ),
        ),
      );
    }

    final screenWidth = MediaQuery.maybeSizeOf(context)?.width ?? 0;
    Widget rowContent = ConstrainedBox(
      constraints: BoxConstraints(minHeight: _minHeight),
      child: Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: body),
            if (valueBlock != null) ...[
              const Gap(BullSpacing.sm),
              if (screenWidth > 0)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: screenWidth * 0.4),
                  child: valueBlock,
                )
              else
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    heightFactor: 1,
                    child: valueBlock,
                  ),
                ),
            ],
            if (trailing case final trailingWidget?) ...[
              const Gap(BullSpacing.sm),
              trailingWidget,
            ],
            if (displayChevron) ...[
              const Gap(BullSpacing.xs),
              BullGlyph(
                BullGlyphShape.chevronRight,
                size: 20,
                color: colors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );

    if (effectiveTap != null && tapLabel == null) {
      rowContent = Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: effectiveTap, child: rowContent),
      );
    }
    if (onTap != null && trailing == null && tapLabel == null) {
      // The whole row is one control: announce it as a button, dimmed while
      // disabled.
      rowContent = MergeSemantics(
        child: Semantics(button: true, enabled: enabled, child: rowContent),
      );
    }

    if (!enabled) {
      rowContent = Opacity(opacity: 0.5, child: rowContent);
    }

    return rowContent;
  }
}
