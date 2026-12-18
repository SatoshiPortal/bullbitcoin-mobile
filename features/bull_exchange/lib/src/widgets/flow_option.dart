import 'package:bull_ui/bull_ui.dart';

/// A choice of a flow page (prototype `ex-sell-from`, `ex-dca-wallet`): a
/// list row with its [title], an optional muted [description] and [leading]
/// coin or icon. A row that opens the next step shows a chevron; a [selected]
/// row of a pick shows a check instead.
Widget flowOption(
  BuildContext context, {
  required String title,
  String? description,
  Widget? leading,
  bool? selected,
  bool enabled = true,
  required VoidCallback onTap,
}) {
  final row = BullListRow(
    title: title,
    subtitle: description,
    leading: leading,
    density: BullListRowDensity.tall,
    enabled: enabled,
    onTap: onTap,
    trailing: selected == true
        ? BullIcon(BullIcons.check, color: context.bull.text)
        : null,
    showChevron: selected == null,
  );
  return selected == null ? row : Semantics(selected: selected, child: row);
}
