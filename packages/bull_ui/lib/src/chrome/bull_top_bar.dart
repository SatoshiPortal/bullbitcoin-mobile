import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_glyph.dart';
import 'package:material_ui/material_ui.dart';

/// Top bar — back button + centered title + an optional trailing action, with
/// an optional red-dot badge on the trailing action to flag an active filter.
///
/// Both buttons keep the 48dp minimum tap target, so they never use
/// `VisualDensity.compact`: that density shrinks an `IconButton` to 40dp.
class BullTopBar extends StatelessWidget {
  const BullTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.onAction,
    this.actionIcon,
    this.actionBadge = false,
    this.actionTooltip,
    this.trailing,
    this.color,
    this.titleWidget,
  }) : assert(
         actionIcon == null || actionTooltip != null,
         'A custom actionIcon needs an actionTooltip naming it for screen readers',
       ),
       assert(
         trailing == null || onAction == null,
         'Pass either trailing or onAction, not both',
       );

  /// The centered title text. Ignored when [titleWidget] is supplied.
  final String title;

  /// Back-button callback. When null, no back button is shown.
  final VoidCallback? onBack;

  /// Trailing-action callback. When null, no trailing action is shown.
  final VoidCallback? onAction;

  /// Trailing-action icon (e.g. `BullIcons.tune`). Defaults to a close icon.
  final IconData? actionIcon;

  /// When true, paints a small red dot over the trailing action — used to flag
  /// that a filter is currently active.
  final bool actionBadge;

  /// Accessible name of the trailing action. Defaults to the localized
  /// "Close" when [actionIcon] is null; required with a custom [actionIcon].
  final String? actionTooltip;

  /// Optional custom trailing control (e.g. a compact Skip or language action).
  /// Mutually exclusive with [onAction].
  final Widget? trailing;

  /// Optional background colour. Transparent when null.
  final Color? color;

  /// Replaces the centered [title] text — e.g. a logo. Takes a widget rather
  /// than a flag so the asset stays in the app and out of the design system.
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final material = MaterialLocalizations.of(context);
    // Material 3 sizes a bare IconButton at 40 dp. The back and close controls
    // are frequent, so both keep a 48 dp box instead.
    final tapTarget = IconButton.styleFrom(
      minimumSize: const Size.square(48),
      padding: const EdgeInsets.all(12),
    );
    Widget bar(double bottomGap) => Container(
      color: color,
      padding: EdgeInsets.only(bottom: bottomGap, left: 8, right: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (onBack != null)
            IconButton(
              icon: const BullGlyph(BullGlyphShape.back),
              tooltip: material.backButtonTooltip,
              onPressed: onBack,
              iconSize: 24,
              color: colors.text,
              style: tapTarget,
            )
          else if (onAction != null || trailing != null)
            const SizedBox(width: 48),
          Expanded(
            // A 48 dp minimum slot centers the title on the 48 dp icon buttons
            // at any text scale. Aligning on the row's bottom edge instead puts
            // the caption line half below the icons' center.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              // heightFactor keeps the slot shrink-wrapped to its title: a
              // taller custom titleWidget grows the bar, and the centre still
              // lines it up with the icons.
              child: Center(
                heightFactor: 1,
                child:
                    titleWidget ??
                    // Field Manual bar title: small, bold, tracked uppercase;
                    // screen readers keep the original casing.
                    Semantics(
                      header: true,
                      label: title,
                      child: ExcludeSemantics(
                        child: Text(
                          title.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.bullType.caption.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                            color: colors.text,
                          ),
                        ),
                      ),
                    ),
              ),
            ),
          ),
          if (trailing != null)
            trailing!
          else if (onAction != null)
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconButton(
                  icon: actionIcon != null
                      ? BullIcon(actionIcon!)
                      : const BullGlyph(BullGlyphShape.close),
                  tooltip:
                      actionTooltip ??
                      (actionIcon == null ? material.closeButtonTooltip : null),
                  onPressed: onAction,
                  iconSize: 24,
                  color: colors.text,
                  style: tapTarget,
                ),
                if (actionBadge)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            )
          else if (onBack != null)
            const SizedBox(width: 48),
        ],
      ),
    );

    // An AppBar's flexibleSpace spans the status-bar inset as well as the
    // toolbar, so a bar anchored at its top draws the controls under the
    // status bar. Keep the content in the toolbar band below the inset and
    // stack it against the bottom, where the page content begins.
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) => Align(
          alignment: Alignment.bottomCenter,
          child: bar(_bottomGapWithin(constraints)),
        ),
      ),
    );
  }

  /// Gap kept under the controls: [BullSizes.touchTarget] of content plus an
  /// 8 dp gap fills the standard 56 dp toolbar band. A shorter band (the
  /// [BullSizes.topBar] shell bar is 52 dp) gives up the gap instead of
  /// pushing the controls up under the status-bar inset.
  double _bottomGapWithin(BoxConstraints constraints) {
    if (!constraints.hasBoundedHeight) return _bottomGap;
    final free = constraints.maxHeight - BullSizes.touchTarget;
    return math.min(_bottomGap, math.max(0, free));
  }

  static const double _bottomGap = 8;
}
