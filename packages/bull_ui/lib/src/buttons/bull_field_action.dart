import 'package:material_ui/material_ui.dart';

import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// A secondary field action: a muted icon or a red text link in a 48×48
/// touch target.
class BullFieldAction extends StatelessWidget {
  const BullFieldAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.child,
    this.decorateChild = true,
  }) : assert(icon == null || child == null);

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Decorative content for a field action owned by the supplied callback.
  final Widget? child;

  /// False when [child] already draws its own surface.
  final bool decorateChild;

  @override
  Widget build(BuildContext context) {
    final content = child;
    final enabled = onPressed != null;
    // Prototype `.field` actions: a plain muted icon, or a red text link
    // such as MAX, inside a 48dp target. No filled box.
    final color = enabled
        ? context.bull.textMuted
        : context.bull.textMuted.withValues(alpha: 0.4);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: onPressed,
      focusable: enabled,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            onLongPress: onPressed == null ? null : () {},
            customBorder: const CircleBorder(),
            child: !decorateChild && content != null
                ? ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: BullSizes.touchTarget,
                      minHeight: BullSizes.touchTarget,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: content,
                    ),
                  )
                : SizedBox.square(
                    dimension: BullSpacing.xxl,
                    child: Center(
                      child: content != null
                          ? IconTheme.merge(
                              data: IconThemeData(color: color, size: 20),
                              child: DefaultTextStyle.merge(
                                style: TextStyle(color: color),
                                child: content,
                              ),
                            )
                          : icon != null
                          ? Icon(icon, color: color, size: 20)
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: BullSpacing.xs,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label.toUpperCase(),
                                  maxLines: 1,
                                  style: context.bullType.label.copyWith(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1,
                                    color: enabled
                                        ? context.bull.primaryText
                                        : context.bull.textMuted,
                                  ),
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
