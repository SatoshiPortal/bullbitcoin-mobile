import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';

/// A named icon action for the trailing compartment of an input.
final class BullInputAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const BullInputAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      label: tooltip,
      button: true,
      enabled: onPressed != null,
      focusable: onPressed != null,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: BullSizes.touchTarget,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            foregroundColor: colors.text,
            disabledForegroundColor: colors.textMuted,
            padding: EdgeInsets.zero,
            minimumSize: const Size.square(BullSizes.touchTarget),
            visualDensity: VisualDensity.standard,
            shape: const RoundedRectangleBorder(),
          ),
          icon: BullIcon(
            icon,
            size: BullSpacing.lg,
            color: onPressed == null ? colors.textMuted : colors.text,
          ),
        ),
      ),
    );
  }
}
