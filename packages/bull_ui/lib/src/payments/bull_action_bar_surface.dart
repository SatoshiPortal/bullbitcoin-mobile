import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';

/// The bottom edge of a screen: a background that reaches the screen edge
/// with [child] above the bottom safe-area inset, and no hairline, shadow or
/// surface colour.
///
/// With [onScene] the background is the OLED black of the payment scene and
/// [child] is built in a dark theme, in both themes. Otherwise the background
/// is the theme background and [child] keeps the surrounding theme.
class BullActionBarSurface extends StatelessWidget {
  const BullActionBarSurface({
    super.key,
    required this.onScene,
    required this.child,
  });

  final bool onScene;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final padded = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.md,
          BullSpacing.xs,
          BullSpacing.md,
          BullSpacing.md,
        ),
        child: child,
      ),
    );
    if (!onScene) {
      return ColoredBox(color: context.bull.background, child: padded);
    }
    return ColoredBox(
      color: AppColors.dark.background,
      child: Theme(data: AppTheme.themeData(AppThemeType.dark), child: padded),
    );
  }
}
