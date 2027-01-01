import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

enum AtlasExchangeOrder { buy, sell, recurring, withdraw, pay }

const _payoutAddress = 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';
const atlasExchangeRecipient = 'Demo recipient';

/// Resolved fixture data for the same order pages the app mounts.
Widget exchangeOrderFixture(
  BuildContext context,
  AtlasEntry entry,
  AtlasExchangeOrder order,
) {
  final loc = ExchangeLocalizations.of(context);
  final variant = AtlasFixtureVariants.of(context, entry.id);
  final buy = order == AtlasExchangeOrder.buy;
  final sell = order == AtlasExchangeOrder.sell;
  final recurring = order == AtlasExchangeOrder.recurring;
  final withdraw = order == AtlasExchangeOrder.withdraw;
  final pay = order == AtlasExchangeOrder.pay;
  final title = switch (order) {
    AtlasExchangeOrder.buy => loc.exchangeBuyTitle,
    AtlasExchangeOrder.sell => loc.exchangeSellTitle,
    AtlasExchangeOrder.recurring => loc.exchangeRecurringBuyTitle,
    AtlasExchangeOrder.withdraw => loc.exchangeWithdrawTitle,
    AtlasExchangeOrder.pay => loc.payTitle,
  };
  final amount = FormatAmount.fiat(120, 'CAD');
  final magnitude = FormatAmount.fiatMagnitude(120);
  final balance = loc.exchangeBalanceOf('CAD');
  void select(String state) =>
      AtlasFixtureVariants.select(context, entry.id, state);
  void exit() => AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard');
  void backToEntry() => select('entry');
  if (variant == 'no-balance' && (buy || recurring)) {
    return ExchangeUnfundedBuyPage(
      recurring: recurring,
      onBack: exit,
      onFund: () => AtlasLink.open(context, 'exchange-fund'),
    );
  }
  if (variant == 'review') {
    if (recurring) {
      return ExchangeRecurringBuyReviewPage(
        amount: magnitude,
        frequency: loc.exchangeEveryWeek,
        currency: 'CAD',
        destination: loc.globalDefaultBitcoinWalletLabel,
        address: _payoutAddress,
        onBack: backToEntry,
      );
    }
    if (withdraw) {
      return ExchangeWithdrawalReviewPage(
        amount: magnitude,
        currency: 'CAD',
        accountLabel: loc.withdrawConfirmBankAccount,
        account: '•••• 0042',
        recipient: atlasExchangeRecipient,
        onBack: backToEntry,
      );
    }
    return ExchangeQuoteReviewPage(
      title: title,
      rows: [
        for (final (label, value) in [
          if (buy) (loc.exchangePayWith, balance),
          if (sell) (loc.exchangeGetPaidIn, balance),
          if (pay) (loc.payRecipientName, atlasExchangeRecipient),
        ])
          (label: label, value: value, unit: null),
      ],
      total: buy
          ? (label: loc.buyConfirmYouPay, value: magnitude, unit: 'CAD')
          : null,
      hero: ExchangePaymentReviewAmount(amount: magnitude, unit: 'CAD'),
      orderReference: '0042',
      confirmLabel: pay ? loc.exchangePayAmount(amount) : null,
      canConfirm: false,
      onConfirm: () {},
      onRetry: backToEntry,
      onBack: backToEntry,
    );
  }
  final error = variant == 'error'
      ? (sell ? loc.sellMaxUnavailable : loc.exchangeAmountOverBalance(amount))
      : null;
  final wallet = loc.globalDefaultBitcoinWalletLabel;
  ExchangeOrderBalanceChoice<String> choice(
    ExchangeOrderBalanceRole role,
    String value,
    String label,
  ) => ExchangeOrderBalanceChoice(
    role: role,
    value: value,
    choices: [
      (
        value: value,
        label: label,
        subtitle: null,
        leading: null,
        dividerBefore: false,
      ),
    ],
  );
  return ExchangeAmountPage(
    title: title,
    onBack: pay && variant == 'entry' ? () => select('recipients') : exit,
    header: pay
        ? ExchangeOrderAccountCaption(
            account:
                '$atlasExchangeRecipient · ${loc.fundExchangeMethodEmailETransfer}',
          )
        : null,
    amount: ExchangeOrderAmountInput(
      code: sell ? 'sats' : 'CAD',
      decimals: sell ? 0 : 2,
      draftText: sell ? '100000' : '120.00',
      error: error != null,
    ),
    caption: recurring
        ? ExchangeRecurringBuyCaption(
            error: error,
            frequencies: const {'hourly', 'daily', 'weekly', 'monthly'},
            selected: 'weekly',
            frequencyLabel: (name) => switch (name) {
              'hourly' => loc.dcaConfirmFrequencyHourly,
              'daily' => loc.dcaConfirmFrequencyDaily,
              'weekly' => loc.dcaConfirmFrequencyWeekly,
              _ => loc.dcaConfirmFrequencyMonthly,
            },
            onFrequency: (_) {},
          )
        : ExchangeAmountCaption(error: error),
    rows: [
      if (recurring)
        ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.payWith,
          segmentWhenFew: true,
          value: 'CAD',
          choices: [
            (
              value: 'CAD',
              label: balance,
              subtitle: null,
              leading: null,
              dividerBefore: false,
            ),
            (
              value: 'USD',
              label: loc.exchangeBalanceOf('USD'),
              subtitle: null,
              leading: null,
              dividerBefore: false,
            ),
          ],
          onChanged: (_) {},
        ),
      if (buy) ...[
        choice(ExchangeOrderBalanceRole.payWith, 'CAD', balance),
        choice(ExchangeOrderBalanceRole.sendTo, 'wallet', wallet),
      ],
      if (sell) ...[
        choice(ExchangeOrderBalanceRole.from, 'wallet', wallet),
        choice(ExchangeOrderBalanceRole.receiveIn, 'CAD', balance),
      ],
      if (withdraw) choice(ExchangeOrderBalanceRole.from, 'CAD', balance),
    ],
    actionLabel: switch (order) {
      AtlasExchangeOrder.recurring => loc.dcaSetupContinue,
      AtlasExchangeOrder.withdraw => loc.withdrawAmountContinue,
      AtlasExchangeOrder.pay => loc.continueButton,
      _ => loc.exchangeReviewButton,
    },
    onAction: error == null ? () => select('review') : null,
  );
}
