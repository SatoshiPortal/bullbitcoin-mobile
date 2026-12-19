import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A Recurring buy or Auto-buy row on the Exchange dashboard (prototype
/// `ex-dash` `.li.compact`): glyph, name, caption and its switch.
class ExchangeDashboardToggleTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final String? caption;

  /// Shown under the row in the error colour, when a change failed.
  final String? problem;
  final Widget control;
  final VoidCallback? _onTap;
  final bool _isSwitch;

  ExchangeDashboardToggleTile({
    super.key,
    required this.label,
    required this.icon,
    this.caption,
    this.problem,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) : _isSwitch = true,
       _onTap = onChanged == null ? null : (() => onChanged(!value)),
       control = BullSwitch(value: value, onChanged: onChanged);

  /// A row whose control is not a switch, such as a pending action.
  const ExchangeDashboardToggleTile.withControl({
    super.key,
    required this.label,
    required this.icon,
    this.caption,
    this.problem,
    required this.control,
  }) : _isSwitch = false,
       _onTap = null;

  @override
  Widget build(BuildContext context) {
    Widget row = BullListRow(
      title: label,
      subtitle: caption,
      icon: icon,
      density: BullListRowDensity.compact,
      trailing: control,
      onTap: _onTap,
    );
    // The whole row is the switch: one node carries its name, caption and
    // state, and tapping anywhere on it toggles.
    if (_isSwitch) row = MergeSemantics(child: row);
    final problem = this.problem;
    if (problem == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        Padding(
          padding: const EdgeInsetsDirectional.only(bottom: BullSpacing.xs),
          child: Text(
            problem,
            style: context.bullType.caption.copyWith(color: context.bull.error),
          ),
        ),
      ],
    );
  }
}

/// The Limit orders row on the Exchange dashboard (prototype `ex-dash`): how
/// many are open, and a chevron to them.
class ExchangeLimitOrdersRow extends StatelessWidget {
  final String title;
  final String? caption;
  final VoidCallback? onTap;

  /// Replaces the chevron, for example with Retry when loading failed.
  final Widget? trailing;

  const ExchangeLimitOrdersRow({
    super.key,
    required this.title,
    this.caption,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => BullListRow(
    title: title,
    subtitle: caption,
    icon: BullIcons.showChart,
    density: BullListRowDensity.compact,
    trailing: trailing,
    showChevron: trailing == null,
    onTap: onTap,
  );
}
