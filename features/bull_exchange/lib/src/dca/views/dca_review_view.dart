import 'package:bull_exchange/src/buy/buy_payout_method_label.dart';
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeRecurringBuyReviewPage;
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
    // Prototype `ex-dca-review`: the amount and how often, where it comes
    // from and goes to.
    return ExchangeRecurringBuyReviewPage(
      onBack: () => onEvent(const DcaBackPressed()),
      busy: busy,
      amount: amount,
      frequency: dcaEveryLabel(context, plan.frequency),
      currency: plan.currency.code.toUpperCase(),
      destination: dcaPayoutLabel(context, plan.payout),
      address: plan.payout.address,
      lightning: plan.payout.network == BtcNetwork.lightning,
      problem: problem == null ? null : ExchangeAmountProblem(problem),
      onConfirm: busy ? null : () => onEvent(const DcaConfirmPressed()),
    );
  }
}

/// Where the runs go: the app wallet by its name in Buy, else what the user's own address is.
String dcaPayoutLabel(BuildContext context, DcaPayout payout) =>
    payout.wallet?.displayLabel(context) ??
    switch (payout.network) {
      BtcNetwork.lightning => context.loc.dcaWalletTypeLightning,
      BtcNetwork.bitcoin ||
      BtcNetwork.liquid => context.loc.buyConfirmExternalWallet,
    };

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
