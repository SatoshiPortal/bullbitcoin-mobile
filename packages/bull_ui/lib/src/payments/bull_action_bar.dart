import 'package:material_ui/material_ui.dart';

import '../buttons/bull_tool_button.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';

/// One button of a [BullActionBar].
class BullActionBarItem {
  const BullActionBarItem({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.selected,
    this.disabled = false,
  });

  /// Translated name, also the accessible name.
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// The current choice: drawn with the primary fill and exposed to semantics.
  /// Null for an action that is not a toggle: no selected state is exposed.
  final bool? selected;

  /// Dimmed and ignoring taps.
  final bool disabled;
}

/// A row of equal-width [BullToolButton]s, with no surface of its own.
class BullActionButtons extends StatelessWidget {
  const BullActionButtons({super.key, required this.items});

  final List<BullActionBarItem> items;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: BullSpacing.xs),
          Expanded(
            // One node per button: the selected state belongs to the button.
            child: MergeSemantics(
              child: Semantics(
                selected: items[i].selected,
                button: true,
                child: BullToolButton(
                  label: items[i].label,
                  icon: items[i].icon,
                  primary: items[i].selected ?? false,
                  disabled: items[i].disabled,
                  onPressed: items[i].onPressed,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The bottom edge of a screen: a background that reaches the screen edge
/// with [child] above the bottom safe-area inset, and no hairline, shadow or
/// surface colour.
///
/// With [onScene] the background is the OLED black of the payment scene and
/// [child] is built in a dark theme, in both themes. Otherwise the background
/// is the theme background and [child] keeps the surrounding theme.
class BullActionBarSurface extends StatelessWidget {
  static final _darkTheme = AppTheme.themeData(AppThemeType.dark);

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
      child: Theme(data: _darkTheme, child: padded),
    );
  }
}

/// Bottom bar of N equal-width tool buttons pinned to the bottom safe area.
/// Used by the payment views (Status | Details) and the RecoverBull scene
/// (New route | Snowflake | Vault key).
///
/// ```dart
/// BullActionBar(
///   onScene: true, // the scene is shown above: OLED black, dark buttons
///   items: [BullActionBarItem(label: 'Snowflake', icon: ..., onPressed: ...)],
/// )
/// ```
class BullActionBar extends StatelessWidget {
  const BullActionBar({
    super.key,
    required this.items,
    required this.onScene,
    this.semanticsLabel,
  });

  final List<BullActionBarItem> items;

  /// See [BullActionBarSurface.onScene].
  final bool onScene;

  /// Accessible name of the group.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return BullActionBarSurface(
      onScene: onScene,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: semanticsLabel,
        child: BullActionButtons(items: items),
      ),
    );
  }
}
