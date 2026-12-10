import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/ui/widgets/flow_option.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullScrollableColumn, BullSpacing, Gap;
import 'package:material_ui/material_ui.dart';

/// Where the sale's fiat goes: the account balance or a recipient.
class SellPayoutPage extends StatelessWidget {
  const SellPayoutPage({super.key, required this.onEvent});

  final void Function(SellFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.loc.sellPayoutTitle),
        leading: BackButton(onPressed: () => onEvent(const SellBackPressed())),
      ),
      body: SafeArea(
        child: BullScrollableColumn(
          padding: const EdgeInsets.all(16),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            flowOption(
              context,
              title: context.loc.sellPayoutBalance,
              description: context.loc.sellBalanceWillBeCredited,
              onTap: () =>
                  onEvent(const SellPayoutPicked(SellPayoutChoice.balance)),
            ),
            const Gap(BullSpacing.xs),
            flowOption(
              context,
              title: context.loc.sellPayoutRecipient,
              onTap: () =>
                  onEvent(const SellPayoutPicked(SellPayoutChoice.recipient)),
            ),
          ],
        ),
      ),
    );
  }
}
