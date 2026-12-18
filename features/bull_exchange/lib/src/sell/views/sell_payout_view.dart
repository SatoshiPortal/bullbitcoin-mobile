import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullIcon,
        BullIcons,
        BullListGroup,
        BullPageShell,
        BullSectionHeader,
        BullSpacing,
        Gap;
import 'package:material_ui/material_ui.dart';

/// Where the sale's fiat goes: the account balance or a recipient.
class SellPayoutView extends StatelessWidget {
  const SellPayoutView({super.key, required this.onEvent});

  final void Function(SellFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    // Prototype `ex-sell-to`: the balance, then someone else.
    return BullPageShell(
      collapsingTitle: context.loc.exchangeGetPaidIn,
      onBack: () => onEvent(const SellBackPressed()),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullSectionHeader(title: context.loc.exchangeYourBalance),
          BullListGroup(
            children: [
              flowOption(
                context,
                title: context.loc.sellPayoutBalance,
                description: context.loc.sellBalanceWillBeCredited,
                leading: const BullIcon(BullIcons.accountBalance),
                onTap: () =>
                    onEvent(const SellPayoutPicked(SellPayoutChoice.balance)),
              ),
            ],
          ),
          const Gap(BullSpacing.md),
          BullSectionHeader(title: context.loc.exchangeSomeoneElse),
          BullListGroup(
            children: [
              flowOption(
                context,
                title: context.loc.sellPayoutRecipient,
                leading: const BullIcon(Icons.person_outline),
                onTap: () =>
                    onEvent(const SellPayoutPicked(SellPayoutChoice.recipient)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
