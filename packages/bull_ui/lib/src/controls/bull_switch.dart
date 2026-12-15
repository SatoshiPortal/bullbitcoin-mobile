import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Themed on/off switch (prototype `.sw`).
///
/// A plain pill: a grey [BullTheme.textMuted] track when off, a
/// [BullTheme.primary] track when on, and the same white thumb in both
/// states, with no glyph and no outline. The app's `SwitchThemeData` is
/// [themeData], so every Material [Switch] looks alike.
class BullSwitch extends StatelessWidget {
  const BullSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  /// Current on/off state.
  final bool value;

  /// Fired on toggle. Null renders the switch disabled.
  final ValueChanged<bool>? onChanged;

  /// Accessible name announced by screen readers with the on/off state.
  ///
  /// A Material [Switch] carries no label of its own, so a switch whose caption
  /// is a sibling `Text` is read as an unnamed "switch, off". Pass the
  /// translated caption here: the switch then owns the name. A switch already
  /// inside a [MergeSemantics] that covers its caption leaves this null.
  final String? semanticLabel;

  /// The switch look for [colors], for a `ThemeData.switchTheme` as well as
  /// for [BullSwitch] itself. A disabled switch keeps the look, faded.
  static SwitchThemeData themeData(BullTheme colors) {
    Color faded(Set<WidgetState> states, Color color) =>
        states.contains(WidgetState.disabled)
        ? color.withValues(alpha: 0.38)
        : color;
    bool on(Set<WidgetState> states) => states.contains(WidgetState.selected);
    return SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        // The outline token is too faint on paper and OLED backgrounds to
        // identify the off pill or distinguish its white thumb in light mode.
        (states) =>
            faded(states, on(states) ? colors.primary : colors.textMuted),
      ),
      trackOutlineColor: WidgetStatePropertyAll(colors.transparent),
      trackOutlineWidth: const WidgetStatePropertyAll(0),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => faded(states, colors.onPrimaryFixed),
      ),
      // An invisible glyph keeps Material's full-size thumb in both states.
      thumbIcon: WidgetStatePropertyAll(
        Icon(Icons.circle, color: colors.transparent),
      ),
      padding: EdgeInsets.zero,
      overlayColor: WidgetStatePropertyAll(colors.transparent),
      // Keep Material's padded target: it is what makes the whole control
      // reach 48 dp in both axes. `shrinkWrap` shrinks a switch with no
      // caption to 40 dp high, under the accessibility minimum.
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashRadius: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final themed = SwitchTheme(
      data: themeData(context.bull),
      child: Switch(value: value, onChanged: onChanged),
    );
    final label = semanticLabel;
    if (label == null) return themed;
    return MergeSemantics(
      child: Semantics(label: label, child: themed),
    );
  }
}
