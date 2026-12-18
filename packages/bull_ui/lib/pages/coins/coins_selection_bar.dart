import 'package:bull_ui/bull_ui.dart';

typedef CoinsSelectionActionsData = ({
  String send,
  String sweep,
  String freeze,
  String unfreeze,
  bool canSpend,
  bool canFreeze,
  bool canUnfreeze,
});

/// Sticky bottom bar shown in selection mode (prototype `wa-coins`): outlined
/// Freeze and Sweep, then Send in ink. Spending needs every selected coin to
/// be spendable; when every selected coin is frozen, Freeze becomes Unfreeze.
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
      actions: [
        if (data.canUnfreeze)
          BullButton.secondary(
            label: data.unfreeze,
            uppercase: true,
            compact: true,
            onPressed: onUnfreeze,
          )
        else
          BullButton.secondary(
            label: data.freeze,
            uppercase: true,
            compact: true,
            onPressed: data.canFreeze ? onFreeze : null,
          ),
        BullButton.secondary(
          label: data.sweep,
          uppercase: true,
          compact: true,
          onPressed: data.canSpend ? onSweep : null,
        ),
        BullButton.ink(
          label: data.send,
          uppercase: true,
          compact: true,
          onPressed: data.canSpend ? onSend : null,
        ),
      ],
    );
  }
}
