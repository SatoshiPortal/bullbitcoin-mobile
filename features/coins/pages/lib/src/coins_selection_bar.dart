import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/coins_localizations.dart';

typedef CoinsSelectionActionsData = ({
  bool canLabel,
  bool canSpend,
  bool canFreeze,
  bool canUnfreeze,
});

/// Sticky bottom bar shown in selection mode: Label and Freeze on top, then
/// Sweep and Send in ink below. Spending needs every selected coin to be
/// spendable; when every selected coin is frozen, Freeze becomes Unfreeze.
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
    return BullSelectionActionBar(
      topActions: [
        BullButton.secondary(
          label: loc.coinsLabel,
          uppercase: true,
          compact: true,
          onPressed: data.canLabel ? onLabel : null,
        ),
        if (data.canUnfreeze)
          BullButton.secondary(
            label: loc.coinsUnfreeze,
            uppercase: true,
            compact: true,
            onPressed: onUnfreeze,
          )
        else
          BullButton.secondary(
            label: loc.coinsFreeze,
            uppercase: true,
            compact: true,
            onPressed: data.canFreeze ? onFreeze : null,
          ),
      ],
      actions: [
        BullButton.secondary(
          label: loc.coinsSweep,
          uppercase: true,
          compact: true,
          onPressed: data.canSpend ? onSweep : null,
        ),
        BullButton.ink(
          label: loc.sendTitle,
          uppercase: true,
          compact: true,
          onPressed: data.canSpend ? onSend : null,
        ),
      ],
    );
  }
}
