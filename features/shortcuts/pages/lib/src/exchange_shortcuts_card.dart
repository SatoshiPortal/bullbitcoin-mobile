import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/shortcuts_localizations.dart';

/// The Exchange home's shortcuts: four fixed actions, with no More sheet and
/// nothing to customize.
class ExchangeShortcutsCard extends StatelessWidget {
  const ExchangeShortcutsCard({
    super.key,
    required this.onBuy,
    required this.onSell,
    required this.onPay,
    required this.onActivity,
  });

  final VoidCallback onBuy;
  final VoidCallback onSell;
  final VoidCallback onPay;
  final VoidCallback onActivity;

  @override
  Widget build(BuildContext context) {
    final copy = ShortcutsLocalizations.of(context);
    return BullShortcutBar(
      children: [
        BullShortcut(
          label: copy.buy,
          icon: BullIcons.currencyBitcoin,
          onPressed: onBuy,
        ),
        BullShortcut(
          label: copy.sell,
          icon: BullIcons.paymentsOutlined,
          onPressed: onSell,
        ),
        BullShortcut(
          label: copy.pay,
          icon: BullIcons.receiptLong,
          onPressed: onPay,
        ),
        BullShortcut(
          label: copy.history,
          icon: BullIcons.history,
          onPressed: onActivity,
        ),
      ],
    );
  }
}
