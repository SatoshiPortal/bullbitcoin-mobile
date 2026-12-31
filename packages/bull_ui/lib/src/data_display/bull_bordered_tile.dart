import 'package:bull_ui/src/layout/bull_field_group.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:material_ui/material_ui.dart';

/// Bordered surface used across receive / send / labels flows.
///
/// Rounded rectangle with an [BullTheme.surface] background, a
/// [BullShapes.card] radius and a [BullTheme.border] border. When
/// [onTap]/[onLongPress] is set the whole surface shows an ink ripple;
/// otherwise it is purely visual and nested interactive children keep gesture
/// ownership.
class BullBorderedTile extends StatelessWidget {
  const BullBorderedTile({
    super.key,
    this.onTap,
    this.onLongPress,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
    this.backgroundColor,
  });

  /// Tap callback.
  final VoidCallback? onTap;

  /// Long-press callback.
  final VoidCallback? onLongPress;

  /// Tile content.
  final Widget child;

  /// Inner padding.
  final EdgeInsetsGeometry padding;

  /// Override the surface fill; defaults to [BullTheme.surface].
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final decoration = BoxDecoration(
      color: backgroundColor ?? colors.surface,
      borderRadius: BorderRadius.circular(context.bullShapes.card),
      border: BullFieldGroup.suppliesOutline(context)
          ? null
          : Border.all(color: colors.border),
    );
    final body = Padding(padding: padding, child: child);

    if (onTap == null && onLongPress == null) {
      return DecoratedBox(decoration: decoration, child: body);
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        child: Ink(decoration: decoration, child: body),
      ),
    );
  }
}
