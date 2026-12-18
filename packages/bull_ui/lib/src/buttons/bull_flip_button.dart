import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';

/// Round swap control beside a hero value: flips the unit the value is
/// entered in, for example bitcoin and fiat, or a fee rate and a total.
class BullFlipButton extends StatelessWidget {
  const BullFlipButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  /// What the button switches to, read by assistive technology.
  final String label;

  /// Null shows the button disabled.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: colors.cardBackground,
        shape: CircleBorder(
          side: BorderSide(color: colors.outline, width: 1.5),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: BullSpacing.xxl - 4,
            child: Icon(
              BullIcons.swapVert,
              size: 20,
              color: enabled ? colors.text : colors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
