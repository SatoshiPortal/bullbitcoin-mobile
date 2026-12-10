import 'package:bull_ui/bull_ui.dart';

typedef CoinsSelectionActionsData = ({
  String summary,
  String send,
  String sweep,
  String freeze,
  String unfreeze,
  bool canSpend,
  bool canFreeze,
  bool canUnfreeze,
});

/// Sticky bottom action bar shown in selection mode. Spending is available
/// only when every selected coin is spendable; mixed frozen/unfrozen
/// selections must be resolved first.
class CoinsSelectionBar extends StatelessWidget {
  const CoinsSelectionBar({
    super.key,
    required this.data,
    required this.onSend,
    required this.onSweep,
    required this.onFreeze,
    required this.onUnfreeze,
  });

  final CoinsSelectionActionsData data;
  final VoidCallback onSend;
  final VoidCallback onSweep;
  final VoidCallback onFreeze;
  final VoidCallback onUnfreeze;

  @override
  Widget build(BuildContext context) {
    return BullSelectionActionBar(
      summary: data.summary,
      actions: [
        if (data.canSpend)
          BullToolButton(
            label: data.send,
            icon: BullIcons.arrowUpward,
            onPressed: onSend,
            primary: true,
          ),
        if (data.canSpend)
          BullToolButton(
            label: data.sweep,
            icon: BullIcons.callMerge,
            onPressed: onSweep,
          ),
        if (data.canFreeze)
          BullToolButton(
            label: data.freeze,
            icon: BullIcons.acUnit,
            onPressed: onFreeze,
          ),
        if (data.canUnfreeze)
          BullToolButton(
            label: data.unfreeze,
            icon: BullIcons.lockOpen,
            onPressed: onUnfreeze,
          ),
      ],
    );
  }
}
