import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart';

/// Whose account a new recipient is: the user's own or someone else's. When
/// only the user's own account is permitted the other choice is disabled.
class RecipientOwnerChoice extends StatelessWidget {
  const RecipientOwnerChoice({
    super.key,
    required this.isMine,
    required this.onlyMine,
    required this.onChanged,
  });

  final bool isMine;
  final bool onlyMine;
  final ValueChanged<bool> onChanged;

  static const _mine = 'mine';
  static const _other = 'other';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullSectionHeader(title: context.loc.recipientsAccountOwnerQuestion),
      // Prototype `ex-recipient`: Mine | Someone else as one outlined
      // segmented control. No fitLabels: its LayoutBuilder has no intrinsic
      // height, and the form sits in a BullScrollableColumn.
      BullSegmented(
        items: const {_mine, _other},
        initialValue: isMine ? _mine : _other,
        outlined: true,
        disabledItems: onlyMine ? const {_other} : const {},
        labelBuilder: (value) => value == _mine
            ? context.loc.recipientsAccountOwnerMine
            : context.loc.recipientsAccountOwnerSomeoneElse,
        onSelected: (value) => onChanged(value == _mine),
      ),
    ],
  );
}
