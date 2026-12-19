import 'package:bull_ui/src/chrome/bull_page_shell.dart';
import 'package:bull_ui/src/inputs/bull_seven_tap_action.dart';
import 'package:bull_ui/src/layout/bull_pattern_background.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// How large a launch wordmark is drawn: the welcome's three short words, or
/// the exchange's longer lines (`x-landing`, `x-web`).
enum BullLaunchHeadlineSize {
  hero(1),
  large(72 / 92),
  medium(64 / 92);

  const BullLaunchHeadlineSize(this.factor);

  /// The share of the welcome wordmark's size.
  final double factor;
}

/// Brand launch layout shared by the first-run wizard welcome (`w-welcome`),
/// the create-or-recover screen (`o-start`) and the signed-out exchange
/// (`x-landing`, `x-web`).
///
/// Paints the red Bull pattern with its bottom OLED scrim, places the brand
/// [logo] (or a back button) at the top start corner, the uppercase
/// [headline] wordmark and its optional [subline] above the pinned [footer],
/// and keeps a light status bar over the red surface.
class BullLaunchShell extends StatelessWidget {
  const BullLaunchShell({
    super.key,
    required this.logo,
    required this.headline,
    required this.footer,
    this.logoActivation,
    this.onLogoRemainingTaps,
    this.headlineSize = BullLaunchHeadlineSize.hero,
    this.subline,
  });

  /// Brand glyph (or a control wrapping it, such as a seven-tap unlocker), or
  /// the back button of a screen the user reached from the app.
  final Widget logo;

  /// How large the wordmark is drawn.
  final BullLaunchHeadlineSize headlineSize;

  /// Text under the wordmark, light on the dark end of the pattern.
  final Widget? subline;

  /// Optional named tap target placed over the glyph without sizing the headline.
  final ({String label, VoidCallback onActivated})? logoActivation;

  /// Optional countdown callback starting on the 4th tap of [logoActivation].
  final ValueChanged<int>? onLogoRemainingTaps;

  /// Wordmark shown in Bebas Neue, uppercased, one word per line unless it
  /// already breaks its own lines (announced in its original casing).
  final String headline;

  /// Pinned bottom area: the actions, or a progress line while busy.
  final Widget footer;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final activation = logoActivation;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Gap(BullSpacing.md),
        Align(alignment: AlignmentDirectional.centerStart, child: logo),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.bottomStart,
            child: _LaunchHeadline(headline, size: headlineSize),
          ),
        ),
        if (subline case final subline?) ...[
          const Gap(BullSpacing.sm),
          DefaultTextStyle.merge(
            style: context.bullType.body.copyWith(
              color: colors.onPrimaryFixed.withValues(alpha: 0.85),
            ),
            child: subline,
          ),
        ],
        const Gap(BullSpacing.lg),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: BullPageShell(
        backgroundColor: colors.primaryFixed,
        background: const BullPatternBackground(),
        scrollable: false,
        body: activation == null
            ? body
            : Stack(
                fit: StackFit.expand,
                children: [
                  body,
                  PositionedDirectional(
                    top: BullSpacing.md,
                    start: 0,
                    child: BullSevenTapAction(
                      label: activation.label,
                      onActivated: activation.onActivated,
                      onRemainingTaps: onLogoRemainingTaps,
                      child: const SizedBox.square(dimension: BullSpacing.xxl),
                    ),
                  ),
                ],
              ),
        footer: Semantics(container: true, child: footer),
      ),
    );
  }
}

/// The wordmark scales down as a block when a translation needs more lines
/// than the space above the footer allows.
class _LaunchHeadline extends StatelessWidget {
  const _LaunchHeadline(this.text, {required this.size});

  final String text;
  final BullLaunchHeadlineSize size;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.display
        .copyWith(
          // Not a type role: the launch layout's own size.
          fontSize: 92, // Brand wordmark.
          height: 0.92,
          letterSpacing: 0.2,
          color: context.bull.onPrimaryFixed,
        )
        .apply(fontSizeFactor: size.factor);
    // One word per line, as on the prototype, unless the copy breaks its own
    // lines ("Pay bills" stays together). Lines never wrap, so a word too
    // wide for the screen scales the block down instead of breaking.
    final upper = text.toUpperCase().trim();
    final lines = upper.contains('\n')
        ? upper.split('\n').map((line) => line.trim()).join('\n')
        : upper.split(RegExp(r'\s+')).join('\n');
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.bottomStart,
      child: Semantics(
        container: true,
        header: true,
        label: text.replaceAll('\n', ' '),
        child: ExcludeSemantics(
          child: Text(lines, style: style, softWrap: false),
        ),
      ),
    );
  }
}
