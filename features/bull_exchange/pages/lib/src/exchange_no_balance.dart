import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

final class ExchangeUnfundedBuyPage extends StatelessWidget {
  final bool recurring;
  final VoidCallback onBack;
  final VoidCallback onFund;

  const ExchangeUnfundedBuyPage({
    this.recurring = false,
    required this.onBack,
    required this.onFund,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullPageShell(
      title: recurring ? loc.exchangeRecurringBuyTitle : loc.exchangeBuyTitle,
      onBack: onBack,
      body: const SizedBox.shrink(),
      footer: ExchangeNoBalance(
        title: recurring
            ? loc.dcaSetupInsufficientBalance
            : loc.buyInputInsufficientBalance,
        message: recurring
            ? loc.dcaSetupInsufficientBalanceMessage
            : loc.buyInputInsufficientBalanceMessage,
        fundLabel: recurring
            ? loc.dcaSetupFundAccount
            : loc.buyInputFundAccount,
        onFund: onFund,
      ),
    );
  }
}

/// No balance can fund the order: says so (prototype `.note`, a red line with
/// no fill) and offers to fund the account. Shared by Buy, Recurring buy and
/// Limit orders.
class ExchangeNoBalance extends StatelessWidget {
  const ExchangeNoBalance({
    super.key,
    required this.title,
    required this.message,
    required this.fundLabel,
    required this.onFund,
  });

  final String title;
  final String message;
  final String fundLabel;
  final VoidCallback onFund;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullNotice(title: title, body: message, tone: BullNoticeTone.error),
      const Gap(BullSpacing.sm),
      BullButton.primary(label: fundLabel, uppercase: true, onPressed: onFund),
    ],
  );
}
