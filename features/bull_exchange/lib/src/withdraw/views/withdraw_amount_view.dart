import 'package:bull_exchange/src/exchange_balance_display.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/withdraw/presentation/withdraw_flow.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAmountCaption,
        ExchangeAmountPage,
        ExchangeOrderAmountInput,
        ExchangeOrderBalanceChoice,
        ExchangeOrderBalanceRole;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The amount step of the withdraw flow while it is editing: the currency of
/// a funded balance and the fiat amount. The step checks it on Continue.
class WithdrawAmountView extends StatelessWidget {
  const WithdrawAmountView({
    super.key,
    required this.open,
    required this.editing,
    required this.onEvent,
  });

  final WithdrawOpen open;
  final AmountEditing editing;
  final void Function(WithdrawFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    final market = editing.draft.market;
    final inFiat = editing.draft.unit == AmountUnit.fiat;
    final balance = editing.context.balanceOf(market.currency);
    final markets = amountMarkets(
      withdrawAmountPolicy,
      open.context.amountContext,
    );
    final problem = editing.problem;
    final quote = editing.quote;
    // Prototype `ex-withdraw`: over the balance, the amount turns red and
    // says so under "of … · Max" while it is typed, and Continue waits.
    final over = switch (checkAmount(
      withdrawAmountPolicy,
      editing.draft,
      quote,
      editing.context,
    )) {
      AmountCheckRefused(problem: final AmountOverBalance refused) => refused,
      _ => null,
    };
    final error = (problem ?? over)?.toTranslated(
      context,
      market.currency.code,
    );
    return ExchangeAmountPage(
      title: context.loc.exchangeWithdrawTitle,
      // The flow's first page: its navigator can't pop it, so Back is the
      // flow's event, never implied.
      onBack: () => onEvent(const WithdrawBackPressed()),
      amount: ExchangeOrderAmountInput(
        initialText: editing.draft.text,
        code: inFiat ? market.currency.code : BitcoinUnit.sats.code,
        decimals: inFiat ? market.currency.decimals : BitcoinUnit.sats.decimals,
        equivalent: exchangeAmountEquivalent(editing, BitcoinUnit.sats),
        onTyped: (text) => onEvent(WithdrawAmountChanged(AmountTyped(text))),
        error: error != null,
      ),
      // Prototype `ex-withdraw`: "of $120,504.84 · Max".
      caption: ExchangeAmountCaption(
        error: error,
        text: context.loc.exchangeAmountOf(
          context.formatExchangeBalance(balance, market.currency.code),
        ),
        maxLabel: context.loc.buyMax,
        onMax: balance > 0
            ? () => onEvent(
                WithdrawAmountChanged(
                  AmountTyped(
                    balance.toStringAsFixed(market.currency.decimals),
                  ),
                ),
              )
            : null,
      ),
      rows: [
        ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.from,
          // The first row: no hairline above (prototype `.list`).
          topDivider: false,
          value: market.currency.code,
          choices: [
            for (final market in markets)
              (
                value: market.currency.code,
                label: exchangeBalanceLabel(
                  context,
                  market.currency.code,
                  editing.context.balanceOf(market.currency),
                ),
                subtitle: null,
                leading: null,
                dividerBefore: false,
              ),
          ],
          onChanged: (code) {
            if (ExchangeCatalog.parse(code) case KnownCurrency(:final market)) {
              onEvent(WithdrawAmountChanged(AmountMarketChosen(market)));
            }
          },
        ),
      ],
      notices: [
        if (quote case RateFailed(:final problem))
          ExchangeAmountProblem(problem.toTranslated(context)),
      ],
      actionLabel: context.loc.withdrawAmountContinue,
      onAction: over != null
          ? null
          : () => onEvent(const WithdrawAmountChanged(AmountContinuePressed())),
      secondaryActions: [
        if (quote is RateFailed)
          BullButton.secondary(
            label: context.loc.retry,
            onPressed: () =>
                onEvent(const WithdrawAmountChanged(AmountRateRetryPressed())),
          ),
      ],
    );
  }
}
