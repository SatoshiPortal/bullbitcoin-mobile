import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_full_value_row.dart';
import 'exchange_review_page.dart';

final class ExchangePaymentReviewAmount extends StatelessWidget {
  final String amount;
  final String unit;
  final String? caption;

  const ExchangePaymentReviewAmount({
    required this.amount,
    required this.unit,
    this.caption,
    super.key,
  });

  @override
  Widget build(BuildContext context) =>
      BullAmountHero(amount: amount, unit: unit, fiat: caption);
}

final class ExchangeRecurringBuyReviewPage extends StatelessWidget {
  final String amount;
  final String frequency;
  final String currency;
  final String destination;
  final String address;
  final bool lightning;
  final bool busy;
  final Widget? problem;
  final VoidCallback onBack;
  final VoidCallback? onConfirm;

  const ExchangeRecurringBuyReviewPage({
    required this.amount,
    required this.frequency,
    required this.currency,
    required this.destination,
    required this.address,
    this.lightning = false,
    this.busy = false,
    this.problem,
    required this.onBack,
    this.onConfirm,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return ExchangeReviewPage(
      title: loc.exchangeRecurringBuyTitle,
      onBack: onBack,
      busy: busy,
      hero: ExchangePaymentReviewAmount(
        amount: amount,
        unit: currency,
        caption: frequency,
      ),
      rows: [
        _row(loc.exchangePayWith, loc.exchangeBalanceOf(currency)),
        _row(loc.exchangeSendTo, destination),
        exchangeFullValueRow(
          context,
          lightning
              ? loc.dcaConfirmLightningAddress
              : loc.dcaConfirmPayoutAddress,
          address,
        ),
      ],
      caption: Text(loc.exchangeRecurringBuyCaption),
      below: [?problem],
      action: BullStackAction(
        label: loc.exchangeRecurringBuyStart,
        onPressed: onConfirm,
      ),
    );
  }
}

final class ExchangeWithdrawalReviewPage extends StatelessWidget {
  final String amount;
  final String currency;
  final String accountLabel;
  final String account;
  final String recipient;
  final String? confirmLabel;
  final bool busy;
  final List<Widget> below;
  final VoidCallback onBack;
  final VoidCallback? onConfirm;

  const ExchangeWithdrawalReviewPage({
    required this.amount,
    required this.currency,
    required this.accountLabel,
    required this.account,
    required this.recipient,
    this.confirmLabel,
    this.busy = false,
    this.below = const [],
    required this.onBack,
    this.onConfirm,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return ExchangeReviewPage(
      title: loc.exchangeWithdrawTitle,
      onBack: onBack,
      busy: busy,
      hero: ExchangePaymentReviewAmount(
        amount: amount,
        unit: currency,
        caption: loc.exchangeWithdrawToBank,
      ),
      rows: [
        _row(accountLabel, account),
        _row(loc.withdrawConfirmRecipientName, recipient),
        _row(loc.exchangeSellFrom, loc.exchangeBalanceOf(currency)),
      ],
      below: below,
      action: BullStackAction(
        label: confirmLabel ?? loc.exchangeWithdrawAmount('$amount $currency'),
        onPressed: onConfirm,
      ),
    );
  }
}

BullDetailsTableItem _row(String label, String value) =>
    BullDetailsTableItem(label: label, displayValue: value, mutedLabel: true);
