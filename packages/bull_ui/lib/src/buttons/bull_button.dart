import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Button size variants.
enum BullButtonSize {
  /// Compact button (fixed width by default).
  small,

  /// Full-width / large button.
  large,
}

enum _BullButtonRole { primary, secondary, ghost, onDark, ink }

/// Themed action button. Prefer [BullButton.primary], [BullButton.secondary],
/// [BullButton.ghost] and [BullButton.onDark].
/// Legacy colour-based constructors remain available during the Ark migration.
class BullButton extends StatelessWidget {
  const BullButton.primary({
    super.key,
    required this.label,
    required VoidCallback? onPressed,
    this.size = BullButtonSize.large,
    this.iconData,
    this.iconFirst = false,
    this.compact = false,
    this.width,
    this.height,
    this.textStyle,
    this.loading = false,
    this.wrapLabel = false,
    this.uppercase = false,
  }) : _role = _BullButtonRole.primary,
       onPressed = onPressed ?? _ignorePress,
       disabled = onPressed == null || loading,
       bgColor = null,
       textColor = null,
       outlined = false,
       borderColor = null;

  /// Outlined secondary action button: transparent fill, a 1.5 px ink border
  /// and ink foreground so one primary filled CTA stays dominant.
  const BullButton.secondary({
    super.key,
    required this.label,
    required VoidCallback? onPressed,
    this.size = BullButtonSize.large,
    this.iconData,
    this.iconFirst = false,
    this.compact = false,
    this.width,
    this.height,
    this.textStyle,
    this.loading = false,
    this.wrapLabel = false,
    this.uppercase = false,
  }) : _role = _BullButtonRole.secondary,
       onPressed = onPressed ?? _ignorePress,
       disabled = onPressed == null || loading,
       bgColor = null,
       textColor = null,
       outlined = true,
       borderColor = null;

  /// Filled ink action button (prototype `.btn.ink`): the main action of a
  /// screen that already shows the payment, such as Copy invoice or Done.
  const BullButton.ink({
    super.key,
    required this.label,
    required VoidCallback? onPressed,
    this.size = BullButtonSize.large,
    this.iconData,
    this.iconFirst = false,
    this.compact = false,
    this.width,
    this.height,
    this.textStyle,
    this.loading = false,
    this.wrapLabel = false,
    this.uppercase = false,
  }) : _role = _BullButtonRole.ink,
       onPressed = onPressed ?? _ignorePress,
       disabled = onPressed == null || loading,
       bgColor = null,
       textColor = null,
       outlined = false,
       borderColor = null;

  /// Borderless, transparent tertiary action button with ink foreground.
  const BullButton.ghost({
    super.key,
    required this.label,
    required VoidCallback? onPressed,
    this.size = BullButtonSize.large,
    this.iconData,
    this.iconFirst = false,
    this.compact = false,
    this.width,
    this.height,
    this.textStyle,
    this.loading = false,
    this.wrapLabel = false,
    this.uppercase = false,
  }) : _role = _BullButtonRole.ghost,
       onPressed = onPressed ?? _ignorePress,
       disabled = onPressed == null || loading,
       bgColor = null,
       textColor = null,
       outlined = false,
       borderColor = null;

  /// Outlined button designed to sit over dark or red patterned launch surfaces.
  const BullButton.onDark({
    super.key,
    required this.label,
    required VoidCallback? onPressed,
    this.size = BullButtonSize.large,
    this.iconData,
    this.iconFirst = false,
    this.compact = false,
    this.width,
    this.height,
    this.textStyle,
    this.loading = false,
    this.wrapLabel = false,
    this.uppercase = false,
  }) : _role = _BullButtonRole.onDark,
       onPressed = onPressed ?? _ignorePress,
       disabled = onPressed == null || loading,
       bgColor = null,
       textColor = null,
       outlined = true,
       borderColor = null;

  const BullButton.big({
    super.key,
    required this.label,
    required this.onPressed,
    required Color this.bgColor,
    required Color this.textColor,
    this.iconData,
    this.iconFirst = false,
    this.outlined = false,
    this.borderColor,
    this.disabled = false,
    this.height,
    this.width,
    this.textStyle,
    this.compact = false,
  }) : size = BullButtonSize.large,
       loading = false,
       wrapLabel = false,
       uppercase = false,
       _role = null;

  const BullButton.small({
    super.key,
    required this.label,
    required this.onPressed,
    required Color this.bgColor,
    required Color this.textColor,
    this.iconData,
    this.iconFirst = false,
    this.outlined = false,
    this.borderColor,
    this.disabled = false,
    this.height,
    this.width,
    this.textStyle,
    this.compact = false,
  }) : size = BullButtonSize.small,
       loading = false,
       wrapLabel = false,
       uppercase = false,
       _role = null;

  /// Optional leading/trailing icon glyph.
  final IconData? iconData;

  /// Button label (kept intact for semantics and tooltips even when [uppercase] is true).
  final String label;

  /// Explicit legacy fill; role constructors resolve it from the theme.
  final Color? bgColor;

  /// Explicit legacy foreground; null for theme-resolved role constructors.
  final Color? textColor;

  /// When true, the icon precedes the label.
  final bool iconFirst;

  /// Legacy-compatible callback. Check [disabled] for availability.
  /// A disabled role button exposes an inert callback and has no tap handler.
  final VoidCallback onPressed;

  /// When true, draws a border instead of a solid fill.
  final bool outlined;

  /// Size variant.
  final BullButtonSize size;

  /// Border colour when [outlined]; defaults to theme outline or [textColor].
  final Color? borderColor;

  /// When true, dims the button and ignores taps.
  final bool disabled;

  /// When true, the work this button started is running: the button is
  /// disabled and a thin line runs along its bottom edge.
  final bool loading;

  /// Requested height. Role buttons keep a minimum 48 dp target.
  final double? height;

  /// Overrides the default width.
  final double? width;

  /// Overrides the default label text style.
  final TextStyle? textStyle;

  /// Shrink to the label instead of the fixed small width, for a chip-sized
  /// action that sits in a row or a wrap with others.
  final bool compact;

  /// Lets the label wrap and the button grow vertically at large text sizes.
  final bool wrapLabel;

  /// When true, renders the visible text in uppercase while keeping the
  /// original [label] in semantics and tooltips.
  final bool uppercase;

  final _BullButtonRole? _role;

  static void _ignorePress() {}

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    // A disabled primary reads as unavailable (prototype `.btn.off`): paper-2
    // fill and a muted label instead of a faded red.
    final off =
        disabled &&
        (_role == _BullButtonRole.primary || _role == _BullButtonRole.ink);
    final fill = switch (_role) {
      _BullButtonRole.primary => off ? colors.surface : colors.primary,
      _BullButtonRole.secondary => colors.transparent,
      _BullButtonRole.ghost => colors.transparent,
      _BullButtonRole.onDark => colors.transparent,
      _BullButtonRole.ink => off ? colors.surface : colors.actionButton,
      null => bgColor,
    };
    final foreground = switch (_role) {
      _BullButtonRole.primary => off ? colors.textMuted : colors.onPrimary,
      _BullButtonRole.secondary => colors.text,
      _BullButtonRole.ghost => colors.text,
      _BullButtonRole.onDark => colors.onPrimaryFixed,
      _BullButtonRole.ink => off ? colors.textMuted : colors.onActionButton,
      null => textColor,
    };
    // Field Manual line buttons (prototype `.btn.line`): a 1.5 px ink ring.
    final resolvedBorderColor = switch (_role) {
      _BullButtonRole.secondary => colors.text,
      _BullButtonRole.onDark => colors.onPrimaryFixed.withValues(alpha: 0.85),
      _ => borderColor ?? foreground ?? colors.text,
    };
    final borderWidth = _role == null
        ? BullSizes.borderHairline
        : BullSizes.outlinedButtonBorder;
    final radius = BorderRadius.circular(context.bullShapes.button);

    final image = iconData != null
        ? Icon(iconData, size: BullSizes.buttonIcon, color: foreground)
        : const SizedBox.shrink();

    final displayLabel = uppercase ? label.toUpperCase() : label;
    final labelStyle =
        textStyle ??
        context.bullType.label.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: BullSizes.buttonTracking,
        );
    final rawText = wrapLabel
        ? Text(
            displayLabel,
            textAlign: TextAlign.center,
            style: labelStyle.copyWith(color: foreground),
          )
        : compact && _role != null
        // Dialog actions measure intrinsic widths before laying out.
        ? Text(
            displayLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle.copyWith(color: foreground),
          )
        : BullText(
            displayLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
            color: foreground,
          );
    final labelText = Flexible(
      child: uppercase ? ExcludeSemantics(child: rawText) : rawText,
    );

    final button = AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: disabled && !off ? 0.5 : 1,
      child: IgnorePointer(
        ignoring: disabled,
        // Its own ink surface, so the button also works above the navigator.
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: disabled ? null : onPressed,
            borderRadius: radius,
            child: Container(
              height: wrapLabel
                  ? null
                  : _role == null
                  ? height ?? (compact ? 36 : BullSizes.button)
                  : (height ??
                            (compact
                                ? BullSizes.touchTarget
                                : BullSizes.button))
                        .clamp(BullSizes.touchTarget, double.infinity),
              constraints: _role == null
                  ? null
                  : BoxConstraints(
                      minWidth: BullSizes.touchTarget,
                      minHeight: wrapLabel
                          ? (height ?? BullSizes.button).clamp(
                              BullSizes.touchTarget,
                              double.infinity,
                            )
                          : 0,
                    ),
              width:
                  width ??
                  (size == BullButtonSize.large || compact ? null : 160),
              padding: wrapLabel
                  ? const EdgeInsets.symmetric(
                      horizontal: BullSpacing.sm,
                      vertical: BullSpacing.xs,
                    )
                  : compact
                  ? const EdgeInsets.symmetric(horizontal: 16)
                  : height != null
                  ? null
                  : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: fill,
                border: outlined
                    ? Border.all(color: resolvedBorderColor, width: borderWidth)
                    : null,
                borderRadius: radius,
              ),
              child: Row(
                mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (iconData == null) ...[
                    labelText,
                  ] else if (label.isEmpty) ...[
                    image,
                  ] else ...[
                    if (iconFirst) ...[
                      image,
                      const Gap(BullSpacing.xs),
                      labelText,
                    ] else ...[
                      labelText,
                      const Gap(BullSpacing.xs),
                      image,
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final accessibleButton = Semantics(
      button: true,
      enabled: !disabled,
      label: uppercase && label.isNotEmpty ? label : null,
      child: loading
          ? ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  button,
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      color: foreground ?? colors.primary,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ],
              ),
            )
          : button,
    );

    return Builder(
      builder: (context) {
        final overlay = Overlay.maybeOf(context);
        // No tooltip for icon-only buttons (empty label → an empty bubble is
        // worse than none) or when there's no overlay to host one.
        if (overlay == null || label.isEmpty) return accessibleButton;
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
