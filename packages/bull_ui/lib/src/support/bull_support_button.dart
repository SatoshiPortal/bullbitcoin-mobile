import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/support/bull_support_scope.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

enum _BullSupportButtonVariant { primary, secondary, big, icon, text, tile }

/// A "contact support" entry point that runs the app's support action.
///
/// The action comes from the nearest [BullSupportScope]: the button never
/// decides what support means. Without a scope it renders disabled and a tap
/// does nothing.
class BullSupportButton extends StatelessWidget {
  /// Full-width [BullButton.primary] with an uppercase label, for a screen
  /// whose main action is contacting support. [icon] trails the label.
  const BullSupportButton.primary({
    super.key,
    required this.label,
    this.message,
    this.icon,
  }) : color = null,
       bgColor = null,
       textColor = null,
       unreadCount = 0,
       _variant = _BullSupportButtonVariant.primary;

  /// Full-width outlined [BullButton.secondary] with an uppercase label, so a
  /// screen keeps a single primary action. [icon] trails the label.
  const BullSupportButton.secondary({
    super.key,
    required this.label,
    this.message,
    this.icon,
  }) : color = null,
       bgColor = null,
       textColor = null,
       unreadCount = 0,
       _variant = _BullSupportButtonVariant.secondary;

  /// Full-width support button. Defaults to the secondary colours.
  const BullSupportButton.big({
    super.key,
    required this.label,
    this.message,
    this.icon,
    this.bgColor,
    this.textColor,
  }) : color = null,
       unreadCount = 0,
       _variant = _BullSupportButtonVariant.big;

  /// Compact icon button for top bars. Defaults to a chat bubble in
  /// `onPrimary`; [label] becomes its tooltip and semantics label.
  const BullSupportButton.icon({
    super.key,
    required this.label,
    this.message,
    this.icon,
    this.color,
    this.unreadCount = 0,
  }) : bgColor = null,
       textColor = null,
       _variant = _BullSupportButtonVariant.icon;

  /// Text-only button in the primary colour.
  const BullSupportButton.text({super.key, required this.label, this.message})
    : icon = null,
      color = null,
      bgColor = null,
      textColor = null,
      unreadCount = 0,
      _variant = _BullSupportButtonVariant.text;

  /// Icon above its label, for a footer row. Defaults to a headset in
  /// `onSurface`.
  const BullSupportButton.tile({
    super.key,
    required this.label,
    this.message,
    this.icon,
    this.color,
  }) : bgColor = null,
       textColor = null,
       unreadCount = 0,
       _variant = _BullSupportButtonVariant.tile;

  /// Visible label, or the tooltip of [BullSupportButton.icon].
  final String label;

  /// Optional draft forwarded to the support action; `null` = app default.
  final String? message;

  /// Overrides the variant's default glyph (a trailing icon for `.big`).
  final IconData? icon;

  /// Icon (and `.tile` label) colour for `.icon` and `.tile`.
  final Color? color;

  /// Background of `.big`; defaults to `context.bull.secondary`.
  final Color? bgColor;

  /// Label colour of `.big`; defaults to `context.bull.onSecondary`.
  final Color? textColor;

  /// Unread support messages, shown as a count on [BullSupportButton.icon].
  /// Nothing is shown at zero.
  final int unreadCount;

  final _BullSupportButtonVariant _variant;

  static const double _disabledOpacity = 0.5;

  @override
  Widget build(BuildContext context) {
    final scope = BullSupportScope.maybeOf(context);
    final VoidCallback? onTap = scope == null
        ? null
        : () => scope.onContactSupport(context, message: message);

    switch (_variant) {
      case _BullSupportButtonVariant.primary:
        return BullButton.primary(
          label: label,
          iconData: icon,
          uppercase: true,
          onPressed: onTap,
        );
      case _BullSupportButtonVariant.secondary:
        return BullButton.secondary(
          label: label,
          iconData: icon,
          uppercase: true,
          onPressed: onTap,
        );
      case _BullSupportButtonVariant.big:
        final colors = context.bull;
        if (bgColor == colors.primary &&
            (textColor == null || textColor == colors.onPrimary)) {
          return BullButton.primary(
            label: label,
            iconData: icon,
            onPressed: onTap,
          );
        }
        return _CustomBigSupportButton(
          label: label,
          iconData: icon,
          bgColor: bgColor ?? colors.secondary,
          textColor: textColor ?? colors.onSecondary,
          onPressed: onTap,
        );
      case _BullSupportButtonVariant.icon:
        final button = IconButton(
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          visualDensity: VisualDensity.compact,
          // Tooltip needs an Overlay; fall back to a plain semantics label.
          tooltip: Overlay.maybeOf(context) == null ? null : label,
          icon: Badge(
            isLabelVisible: unreadCount > 0,
            label: Text(unreadCount > 99 ? '99+' : '$unreadCount'),
            backgroundColor: context.bull.error,
            textColor: context.bull.onError,
            child: BullIcon(
              icon ?? BullIcons.chatBubbleOutline,
              color: color ?? context.bull.onPrimary,
              size: 24,
            ),
          ),
          onPressed: onTap,
        );
        final labelled = Overlay.maybeOf(context) == null
            ? Semantics(label: label, button: true, child: button)
            : button;
        return _dimWhenDisabled(enabled: onTap != null, child: labelled);
      case _BullSupportButtonVariant.text:
        return _dimWhenDisabled(
          enabled: onTap != null,
          child: TextButton(
            onPressed: onTap,
            child: BullText(
              label,
              style: context.bullType.body,
              color: context.bull.primary,
            ),
          ),
        );
      case _BullSupportButtonVariant.tile:
        final foreground = color ?? context.bull.onSurface;
        return _dimWhenDisabled(
          enabled: onTap != null,
          child: Semantics(
            button: true,
            enabled: onTap != null,
            child: InkWell(
              onTap: onTap,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BullIcon(icon ?? BullIcons.headsetMic, color: foreground),
                  const Gap(8),
                  BullText(
                    label,
                    style: context.bullType.body,
                    color: foreground,
                  ),
                ],
              ),
            ),
          ),
        );
    }
  }

  static Widget _dimWhenDisabled({
    required bool enabled,
    required Widget child,
  }) {
    if (enabled) return child;
    return Opacity(opacity: _disabledOpacity, child: child);
  }
}

class _CustomBigSupportButton extends StatelessWidget {
  const _CustomBigSupportButton({
    required this.label,
    required this.bgColor,
    required this.textColor,
    required this.onPressed,
    this.iconData,
  });

  final String label;
  final IconData? iconData;
  final Color bgColor;
  final Color textColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    final radius = BorderRadius.circular(context.bullShapes.button);
    final labelStyle = context.bullType.label.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: BullSizes.buttonTracking,
    );
    final labelText = Flexible(
      child: BullText(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: labelStyle,
        color: textColor,
      ),
    );
    final accessibleButton = Semantics(
      button: true,
      enabled: !disabled,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: disabled ? BullSupportButton._disabledOpacity : 1,
        child: IgnorePointer(
          ignoring: disabled,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onPressed,
              borderRadius: radius,
              child: Container(
                height: BullSizes.button,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(color: bgColor, borderRadius: radius),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    labelText,
                    if (iconData != null) ...[
                      const Gap(BullSpacing.xs),
                      Icon(
                        iconData,
                        size: BullSizes.buttonIcon,
                        color: textColor,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Builder(
      builder: (context) {
        if (Overlay.maybeOf(context) == null || label.isEmpty) {
          return accessibleButton;
        }
        return Tooltip(
          message: label,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 500),
          child: accessibleButton,
        );
      },
    );
  }
}
