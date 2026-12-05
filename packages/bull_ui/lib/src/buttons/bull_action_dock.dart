import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// One action of a [BullActionDock].
class BullDockAction {
  /// Creates a dock action; a null [onPressed] disables it.
  const BullDockAction({
    required this.label,
    required this.icon,
    this.onPressed,
  });

  /// The action name, supplied by the caller.
  final String label;

  /// The glyph, drawn only by the featured slot.
  final IconData icon;

  /// The callback, or null to disable the action.
  final VoidCallback? onPressed;
}

/// How a [BullActionDock] lays out its actions.
enum BullDockStyle {
  /// Two side buttons around a square featured slot.
  hero,

  /// Equal thirds.
  equal,
}

/// The bottom dock of a wallet screen.
///
/// The hero style puts one featured action in a square outlined slot between
/// two filled side buttons; the equal style gives every action the same cell.
class BullActionDock extends StatelessWidget {
  /// Creates a dock from two or three [actions].
  ///
  /// The constructor is const, so the action count and the upper featured
  /// bound are asserted at build time in debug.
  const BullActionDock({
    super.key,
    required this.actions,
    this.featuredIndex,
    this.style = BullDockStyle.hero,
  }) : assert(
         featuredIndex == null || (featuredIndex >= 0 && featuredIndex <= 2),
       ),
       assert(featuredIndex == null || style == BullDockStyle.hero);

  /// The actions, in reading order.
  final List<BullDockAction> actions;

  /// The index of the featured action; only a hero dock with three actions
  /// takes one.
  final int? featuredIndex;

  /// The layout style.
  final BullDockStyle style;

  /// Height of a side button and of the featured square, in logical px.
  static const double height = 56;

  /// Width of the featured column, in logical px.
  static const double featuredSlot = 64;

  @override
  Widget build(BuildContext context) {
    final requestedFeatured = featuredIndex;
    assert(actions.length == 2 || actions.length == 3);
    assert(
      requestedFeatured == null || requestedFeatured < actions.length,
      'featuredIndex $requestedFeatured is past the last action',
    );
    assert(
      requestedFeatured == null ||
          (actions.length == 3 && style == BullDockStyle.hero),
      'featuredIndex only applies to a hero dock with three actions',
    );
    final Widget row;
    if (style == BullDockStyle.hero && actions.length == 3) {
      final featured = requestedFeatured ?? 1;
      final sides = <BullDockAction>[
        for (var index = 0; index < actions.length; index++)
          if (index != featured) actions[index],
      ];
      row = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _SideButton(action: sides[0])),
            const SizedBox(width: 8),
            SizedBox(
              width: featuredSlot,
              child: Center(child: _FeaturedButton(action: actions[featured])),
            ),
            const SizedBox(width: 8),
            Expanded(child: _SideButton(action: sides[1])),
          ],
        ),
      );
    } else {
      row = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < actions.length; index++) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(child: _SideButton(action: actions[index])),
            ],
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: row,
    );
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton({required this.action});

  final BullDockAction action;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final onPressed = action.onPressed;
    final enabled = onPressed != null;
    final fill = enabled ? colors.primary : colors.outlineVariant;
    final foreground = enabled ? colors.onPrimary : colors.textMuted;
    final radius = BorderRadius.circular(context.bullShapes.button);
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: action.label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: BullActionDock.height),
          child: Material(
            color: fill,
            borderRadius: radius,
            child: InkWell(
              onTap: onPressed,
              borderRadius: radius,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Center(
                  child: Text(
                    action.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: BullTypography.ctaLetterSpacing,
                      color: foreground,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeaturedButton extends StatelessWidget {
  const _FeaturedButton({required this.action});

  final BullDockAction action;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final onPressed = action.onPressed;
    final enabled = onPressed != null;
    final foreground = enabled ? colors.text : colors.textMuted;
    final radius = BorderRadius.circular(context.bullShapes.button);
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: action.label,
        child: SizedBox(
          // Fixed width keeps the square square whatever the label: the
          // featured label ellipsizes rather than widening the dock.
          width: BullActionDock.height,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: BullActionDock.height),
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: foreground, width: 1.5),
                borderRadius: radius,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onPressed,
                  borderRadius: radius,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BullIcon(action.icon, size: 22, color: foreground),
                        const SizedBox(height: 2),
                        Text(
                          action.label.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: context.bullType.caption.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: BullTypography.eyebrowLetterSpacing,
                            color: foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
