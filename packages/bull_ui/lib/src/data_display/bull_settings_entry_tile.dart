import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import 'bull_list_group.dart';

/// The advanced-settings entry (prototype `s-manual`): a ruled compact row
/// with the tune icon, its title, an optional summary below and a chevron.
/// Every screen with Advanced settings uses it, so they all look the same.
/// The title and summary share one named button; the icons are decorative.
class BullSettingsEntryTile extends StatelessWidget {
  const BullSettingsEntryTile({
    super.key,
    required this.label,
    required this.onPressed,
    this.summary,
  });

  final String label;
  final String? summary;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    focusable: onPressed != null,
    label: label,
    value: summary,
    onTap: onPressed,
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.bull.outlineVariant)),
      ),
      child: BullListRow(
        title: label,
        subtitle: summary,
        icon: BullIcons.tune,
        density: BullListRowDensity.compact,
        showChevron: true,
        enabled: onPressed != null,
        onTap: onPressed,
      ),
    ),
  );
}
