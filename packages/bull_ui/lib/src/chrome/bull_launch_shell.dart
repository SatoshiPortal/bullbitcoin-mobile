import 'package:bull_ui/src/chrome/bull_page_shell.dart';
import 'package:bull_ui/src/inputs/bull_seven_tap_action.dart';
import 'package:bull_ui/src/layout/bull_pattern_background.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Brand launch layout shared by the first-run wizard welcome (`w-welcome`)
/// and the create-or-recover screen (`o-start`).
///
/// Paints the red Bull pattern with its bottom OLED scrim, places the brand
/// [logo] at the top start corner, the uppercase [headline] wordmark above
/// the pinned [footer], and keeps a light status bar over the red surface.
class BullLaunchShell extends StatelessWidget {
  const BullLaunchShell({
    super.key,
    required this.logo,
    required this.headline,
    required this.footer,
    this.logoActivation,
    this.onLogoRemainingTaps,
  });

  /// Brand glyph (or a control wrapping it, such as a seven-tap unlocker).
  final Widget logo;

  /// Optional named tap target placed over the glyph without sizing the headline.
  final ({String label, VoidCallback onActivated})? logoActivation;

  /// Optional countdown callback starting on the 4th tap of [logoActivation].
  final ValueChanged<int>? onLogoRemainingTaps;

  /// Wordmark shown in Bebas Neue, uppercased, one word per line (announced
  /// in its original casing).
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
            child: _LaunchHeadline(headline),
          ),
        ),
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
  const _LaunchHeadline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.display.copyWith(
      fontSize: 92, // Brand wordmark: match the launch layout, not a type role.
      height: 0.92,
      letterSpacing: 0.2,
      color: context.bull.onPrimaryFixed,
    );
    // One word per line, as on the prototype. Lines never wrap, so a word too
    // wide for the screen scales the block down instead of breaking.
    final lines = text.toUpperCase().trim().split(RegExp(r'\s+')).join('\n');
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.bottomStart,
      child: Semantics(
        container: true,
        header: true,
        label: text,
        child: ExcludeSemantics(
          child: Text(lines, style: style, softWrap: false),
        ),
      ),
    );
  }
}
