import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_glyph.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A settings-list row: leading icon, title, trailing chevron.
///
/// When [isSuperUser] is true the icon is replaced with an admin glyph tinted
/// brand red.
class BullSettingsEntryItem extends StatelessWidget {
  const BullSettingsEntryItem({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.onLongPress,
    this.iconColor,
    this.textColor,
    this.isSuperUser = false,
    this.trailing,
    this.contentPadding,
    this.leading,
    this.subtitleMaxLines = 2,
  });

  /// Leading icon glyph; without it (and [leading]) the title starts at the
  /// row's edge.
  final IconData? icon;

  /// Row title.
  final String title;

  /// Optional secondary line rendered under [title].
  final String? subtitle;

  /// Tap callback.
  final VoidCallback? onTap;

  /// Long-press callback. A long press is not discoverable on its own: give
  /// the action a translated semantics hint or another visible entry point.
  final VoidCallback? onLongPress;

  /// Icon colour override.
  final Color? iconColor;

  /// Title colour override.
  final Color? textColor;

  /// Renders the super-user (admin) variant.
  final bool isSuperUser;

  /// Trailing widget (defaults to a chevron).
  final Widget? trailing;

  /// Content padding override.
  final EdgeInsetsGeometry? contentPadding;

  /// Leading widget drawn instead of [icon], for a glyph no icon font has.
  final Widget? leading;

  /// Lines [subtitle] may take before it is cut with an ellipsis.
  final int subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final effectiveIcon = isSuperUser ? Icons.admin_panel_settings : icon;
    final effectiveIconColor = isSuperUser
        ? colors.primary
        : (iconColor ?? colors.onSurface);

    return ListTile(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      tileColor: colors.transparent,
      contentPadding: contentPadding,
      leading: isSuperUser
          ? Icon(effectiveIcon, color: effectiveIconColor)
          : leading ??
                (icon == null
                    ? null
                    : Icon(effectiveIcon, color: effectiveIconColor)),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.bullType.body
            .copyWith(fontWeight: FontWeight.w600)
            .copyWith(color: textColor ?? colors.onSurface),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: subtitleMaxLines,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.caption.copyWith(color: colors.textMuted),
            ),
      trailing:
          trailing ??
          BullGlyph(
            BullGlyphShape.chevronRight,
            size: 20,
            color: colors.textMuted,
          ),
      // Field Manual row rhythm: 22 dp glyphs, 12 dp to the text.
      minLeadingWidth: 22,
      horizontalTitleGap: BullSpacing.sm + BullSpacing.xs,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
