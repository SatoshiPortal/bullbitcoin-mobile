import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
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
    this.actionHint,
    this.detail,
    this.tinted = false,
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

  /// Optional route hint for a tappable note; also draws a chevron.
  final String? actionHint;

  /// Extra non-interactive content described by [body] (for example progress).
  final Widget? detail;

  /// Gives warning and error notices a semantic container background.
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final typography = context.bullType;
    final shapes = context.bullShapes;
    // Field Manual: a tone is a bare note (prototype `.note`, a 3 px start
    // bar coloured by the tone, no fill, ink text); `ink` is the filled ink
    // block (prototype `.notice`), which inverts with the theme.
    final block = tone == BullNoticeTone.ink;
    final wash = !tinted
        ? null
        : switch (tone) {
            BullNoticeTone.warning => colors.warningContainer,
            BullNoticeTone.error => colors.errorContainer,
            _ => null,
          };
    final accent = switch (tone) {
      BullNoticeTone.neutral => colors.outline,
      BullNoticeTone.info => colors.info,
      BullNoticeTone.warning => colors.warning,
      BullNoticeTone.error => wash == null ? colors.primaryText : colors.error,
      BullNoticeTone.success => colors.success,
      BullNoticeTone.ink => colors.background,
    };
    final titleColor = block ? colors.background : colors.text;
    final bodyColor = block ? colors.background : colors.text;

    final radius = BorderRadius.circular(block ? shapes.card : 0);
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon case final glyph?) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(glyph, size: 18, color: accent),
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
                if (body.isNotEmpty) const Gap(BullSpacing.xxs),
              ],
              if (body.isNotEmpty)
                Text(
                  body,
                  style: wash != null
                      ? typography.body.copyWith(color: bodyColor)
                      : typography.label.copyWith(
                          fontWeight: FontWeight.w400,
                          height: 1.45,
                          color: block
                              ? bodyColor.withValues(alpha: 0.82)
                              : bodyColor,
                        ),
                ),
              if (detail case final details?) ...[
                const Gap(BullSpacing.xs),
                details,
              ],
              if (action case final embedded?) ...[
                const Gap(BullSpacing.sm),
                embedded,
              ],
            ],
          ),
        ),
        if (onTap != null && actionHint != null) ...[
          const Gap(BullSpacing.xs),
          BullIcon(BullIcons.chevronRight, size: 18, color: colors.textMuted),
        ],
      ],
    );
    Widget card = Container(
      constraints: onTap == null
          ? null
          : const BoxConstraints(minHeight: BullSizes.touchTarget),
      decoration: block
          ? BoxDecoration(color: colors.text, borderRadius: radius)
          : BoxDecoration(
              color: wash,
              border: BorderDirectional(
                start: BorderSide(color: accent, width: BullSizes.noticeAccent),
              ),
            ),
      padding: block
          ? const EdgeInsetsDirectional.fromSTEB(
              BullSpacing.md,
              BullSpacing.sm,
              BullSpacing.md,
              BullSpacing.sm,
            )
          : wash != null
          ? const EdgeInsets.all(BullSpacing.sm)
          : const EdgeInsetsDirectional.fromSTEB(
              BullSpacing.sm + BullSpacing.xs,
              BullSpacing.xs,
              0,
              BullSpacing.xs,
            ),
      child: content,
    );

    if (onTap case final tap?) {
      card = Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: tap, borderRadius: radius, child: card),
      );
      card = Semantics(
        button: true,
        label: switch ((title, body)) {
          (final title?, '') => title,
          (final title?, final body) => '$title\n$body',
          (null, final body) => body,
        },
        hint: actionHint,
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
