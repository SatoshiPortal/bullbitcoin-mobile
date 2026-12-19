import 'package:bull_exchange/src/btc_network_l10n.dart';
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountHero,
        BullDetailsTableItem,
        BullStackAction,
        bullShortIdentifier;
import 'package:bull_ui/pages.dart' show ExchangeReviewPage;
import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

/// The recurring buy before it is created: frequency, amount, balance, order
/// type, network and payout address, with Confirm.
class DcaReviewView extends StatelessWidget {
  const DcaReviewView({
    super.key,
    required this.plan,
    required this.onEvent,
    this.problem,
    this.busy = false,
  });

  final DcaPlan plan;
  final void Function(DcaFlowEvent event) onEvent;
  final String? problem;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final problem = this.problem;
    final amount = FormatAmount.fiat(plan.fiat, plan.currency.code);
    BullDetailsTableItem row(String label, String value) =>
        BullDetailsTableItem(
          label: label,
          displayValue: value,
          mutedLabel: true,
        );
    // Prototype `ex-dca-review`: the amount and how often, where it comes
    // from and goes to.
    return ExchangeReviewPage(
      title: context.loc.exchangeRecurringBuyTitle,
      onBack: () => onEvent(const DcaBackPressed()),
      busy: busy,
      hero: BullAmountHero(
        amount: amount,
        unit: null,
        fiat: dcaEveryLabel(context, plan.frequency),
      ),
      rows: [
        row(
          context.loc.exchangePayWith,
          context.loc.exchangeBalanceOf(plan.currency.code.toUpperCase()),
        ),
        row(
          context.loc.dcaConfirmNetwork,
          exchangeNetworkName(context, plan.payout.network),
        ),
        BullDetailsTableItem(
          label: switch (plan.payout.network) {
            BtcNetwork.lightning => context.loc.dcaConfirmLightningAddress,
            BtcNetwork.bitcoin ||
            BtcNetwork.liquid => context.loc.dcaConfirmPayoutAddress,
          },
          displayValue: bullShortIdentifier(plan.payout.address),
          copyValue: plan.payout.address,
          copiedMessage: context.loc.copiedToClipboard,
          mutedLabel: true,
        ),
      ],
      caption: Text(context.loc.exchangeRecurringBuyCaption),
      below: [?problem == null ? null : ExchangeAmountProblem(problem)],
      action: BullStackAction(
        label: context.loc.exchangeRecurringBuyStart,
        onPressed: busy ? null : () => onEvent(const DcaConfirmPressed()),
      ),
    );
  }
}

/// How often a recurring buy runs, after its amount: "every week".
String dcaEveryLabel(BuildContext context, DcaBuyFrequency frequency) =>
    switch (frequency) {
      DcaBuyFrequency.hourly => context.loc.exchangeEveryHour,
      DcaBuyFrequency.daily => context.loc.exchangeEveryDay,
      DcaBuyFrequency.weekly => context.loc.exchangeEveryWeek,
      DcaBuyFrequency.monthly => context.loc.exchangeEveryMonth,
    };

String dcaFrequencyLabel(BuildContext context, DcaBuyFrequency frequency) =>
    switch (frequency) {
      DcaBuyFrequency.hourly => context.loc.dcaConfirmFrequencyHourly,
      DcaBuyFrequency.daily => context.loc.dcaConfirmFrequencyDaily,
      DcaBuyFrequency.weekly => context.loc.dcaConfirmFrequencyWeekly,
      DcaBuyFrequency.monthly => context.loc.dcaConfirmFrequencyMonthly,
    };
