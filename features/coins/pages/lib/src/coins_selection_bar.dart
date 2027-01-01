import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/coins_localizations.dart';

typedef CoinsSelectionActionsData = ({
  bool canLabel,
  bool canSpend,
  bool canFreeze,
  bool canUnfreeze,
});

/// Sticky bottom bar shown in selection mode: Label, Freeze (or Unfreeze),
/// Sweep, and Send in a horizontal [BullShortcutBar]. Spending needs every
/// selected coin to be spendable; when every selected coin is frozen, Freeze
/// becomes Unfreeze.
class CoinsSelectionBar extends StatelessWidget {
  const CoinsSelectionBar({
    super.key,
    required this.data,
    required this.onLabel,
    required this.onSend,
    required this.onSweep,
    required this.onFreeze,
    required this.onUnfreeze,
  });

  final CoinsSelectionActionsData data;
  final VoidCallback onLabel;
  final VoidCallback onSend;
  final VoidCallback onSweep;
  final VoidCallback onFreeze;
  final VoidCallback onUnfreeze;

  @override
  Widget build(BuildContext context) {
    final loc = CoinsLocalizations.of(context);
    return BullActionBarSurface(
      onScene: false,
      child: BullShortcutBar(
        children: [
          BullShortcut(
            label: loc.coinsLabel,
            icon: BullIcons.sell,
            disabled: !data.canLabel,
            onPressed: onLabel,
          ),
          if (data.canUnfreeze)
            BullShortcut(
              label: loc.coinsUnfreeze,
              icon: BullIcons.lockOpen,
              onPressed: onUnfreeze,
            )
          else
            BullShortcut(
              label: loc.coinsFreeze,
              icon: BullIcons.acUnit,
              disabled: !data.canFreeze,
              onPressed: onFreeze,
            ),
          BullShortcut(
            label: loc.coinsSweep,
            icon: BullIcons.callMerge,
            disabled: !data.canSpend,
            onPressed: onSweep,
          ),
          BullShortcut(
            label: loc.sendTitle,
            icon: BullIcons.arrowUpward,
            disabled: !data.canSpend,
            onPressed: onSend,
          ),
        ],
      ),
    );
  }
}
