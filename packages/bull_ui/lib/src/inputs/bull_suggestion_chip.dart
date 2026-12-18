import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A value offered for a field, such as an earlier note (prototype `.chip`):
/// an outlined card-white chip that fills the field when tapped.
class BullSuggestionChip extends StatelessWidget {
  const BullSuggestionChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.maxWidth = 240,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Optional leading glyph; none by default.
  final IconData? icon;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.chip);
    final icon = this.icon;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        // A 32 dp chip inside a 48 dp target.
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: kMinInteractiveDimension,
            minHeight: kMinInteractiveDimension,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Material(
              color: colors.cardBackground,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: colors.outline),
              ),
              child: InkWell(
                borderRadius: radius,
                onTap: onPressed,
                excludeFromSemantics: true,
                child: Container(
                  height: 32,
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        BullIcon(icon, size: 14, color: colors.textMuted),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.bullType.label.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colors.text,
                          ),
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
    );
  }
}
