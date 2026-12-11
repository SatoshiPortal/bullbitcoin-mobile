import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic tone of [BullNotice]. All colours derive from [BullTheme].
enum BullNoticeTone {
  /// Neutral informational callout on surface container.
  neutral,

  /// Informational highlight with info accent.
  info,

  /// Caution or non-blocking recommendation.
  warning,

  /// Error or blocking problem.
  error,

  /// Positive confirmation or verified state.
  success,

  /// High-contrast dark ink editorial block.
  ink,
}

/// Editorial Field Manual notice with a 3 px left accent bar and semantic
/// theme colouring.
///
/// Distinguishes an embedded [action] control from a whole-card [onTap] so
/// nested interactive semantics never conflict.
class BullNotice extends StatelessWidget {
  const BullNotice({
    super.key,
    required this.body,
    this.title,
    this.tone = BullNoticeTone.neutral,
    this.icon,
    this.action,
    this.onTap,
  }) : assert(
         action == null || onTap == null,
         'Pass either an embedded action widget or a whole-card onTap, not both',
       );

  /// Optional bold title above [body].
  final String? title;

  /// Main notice copy.
  final String body;

  /// Visual and semantic tone.
  final BullNoticeTone tone;

  /// Optional leading icon; defaults to a tone-appropriate icon when omitted
  /// for warning/error/success, and none for neutral/ink.
  final IconData? icon;

  /// Optional embedded action control placed below [body].
  final Widget? action;

  /// Makes the entire notice tappable when no embedded [action] is supplied.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final typography = context.bullType;
    final shapes = context.bullShapes;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final (
      Color fill,
      Color accent,
      Color titleColor,
      Color bodyColor,
    ) = switch (tone) {
      BullNoticeTone.neutral => (
        colors.surfaceContainer,
        colors.outline,
        colors.text,
        colors.textSecondary,
      ),
      BullNoticeTone.info => (
        colors.surfaceContainer,
        colors.info,
        colors.text,
        colors.textSecondary,
      ),
      BullNoticeTone.warning => (
        colors.warningContainer,
        colors.warning,
        colors.text,
        colors.textSecondary,
      ),
      BullNoticeTone.error => (
        colors.errorContainer,
        colors.error,
        colors.text,
        colors.textSecondary,
      ),
      BullNoticeTone.success => (
        colors.successContainer,
        colors.success,
        colors.text,
        colors.textSecondary,
      ),
      BullNoticeTone.ink => (
        dark ? colors.surfaceContainer : colors.secondaryFixed,
        dark ? colors.outline : colors.primary,
        dark ? colors.text : colors.onSecondaryFixed,
        dark ? colors.textMuted : colors.onSurfaceInkMuted,
      ),
    };

    final resolvedIcon =
        icon ??
        switch (tone) {
          BullNoticeTone.warning => Icons.warning_amber_rounded,
          BullNoticeTone.error => Icons.error_outline,
          BullNoticeTone.success => Icons.check_circle_outline,
          BullNoticeTone.info => Icons.info_outline,
          BullNoticeTone.neutral || BullNoticeTone.ink => null,
        };

    final radius = BorderRadius.circular(shapes.card);
    Widget card = Container(
      constraints: onTap == null
          ? null
          : const BoxConstraints(minHeight: BullSizes.touchTarget),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: BorderDirectional(
          start: BorderSide(color: accent, width: BullSizes.noticeAccent),
        ),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(
        BullSpacing.sm,
        BullSpacing.sm,
        BullSpacing.md,
        BullSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (resolvedIcon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(resolvedIcon, size: 18, color: accent),
            ),
            const Gap(BullSpacing.sm),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title case final heading?) ...[
                  Text(
                    heading,
                    style: typography.label.copyWith(
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  const Gap(BullSpacing.xxs),
                ],
                Text(
                  body,
                  style: typography.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: bodyColor,
                  ),
                ),
                if (action case final embedded?) ...[
                  const Gap(BullSpacing.sm),
                  embedded,
                ],
              ],
            ),
          ),
        ],
      ),
    );

    if (onTap case final tap?) {
      card = Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: tap, borderRadius: radius, child: card),
      );
      card = Semantics(
        button: true,
        label: title != null ? '$title\n$body' : body,
        onTap: tap,
        excludeSemantics: true,
        child: card,
      );
    } else if (tone == BullNoticeTone.error || tone == BullNoticeTone.warning) {
      card = Semantics(liveRegion: true, child: card);
    }

    return card;
  }
}
