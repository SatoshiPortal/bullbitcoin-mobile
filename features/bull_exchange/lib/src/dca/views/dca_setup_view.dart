import 'dart:async';

import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/dca/views/dca_review_view.dart'
    show dcaFrequencyLabel;
import 'package:bull_exchange/src/exchange_balance_display.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/fund_exchange_router.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAmountPage,
        ExchangeOrderBalanceChoice,
        ExchangeOrderBalanceRole,
        ExchangeRecurringBuyCaption,
        ExchangeUnfundedBuyPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The DCA amount (fiat, in a funded balance) and frequency.
class DcaSetupView extends StatefulWidget {
  const DcaSetupView({super.key, required this.setup, required this.onEvent});

  final DcaSetup setup;
  final void Function(DcaFlowEvent event) onEvent;

  @override
  State<DcaSetupView> createState() => _DcaSetupViewState();
}

class _DcaSetupViewState extends State<DcaSetupView> {
  late final TextEditingController _amount = TextEditingController(
    text: _editing?.draft.text ?? '',
  );
  final FocusNode _focus = FocusNode();

  AmountEditing? get _editing => switch (widget.setup.amount) {
    final AmountEditing editing => editing,
    AmountNoMarket() ||
    AmountKycDetour() ||
    AmountFundingDetour() ||
    AmountDone() ||
    AmountSessionRejected() => null,
  };

  @override
  void initState() {
    super.initState();
    _amount.addListener(_typed);
  }

  @override
  void didUpdateWidget(DcaSetupView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = _editing?.draft.text;
    if (text != null && text != _amount.text) _amount.text = text;
  }

  void _typed() {
    final editing = _editing;
    if (editing == null || editing.draft.text == _amount.text) return;
    widget.onEvent(DcaAmountChanged(AmountTyped(_amount.text)));
  }

  @override
  void dispose() {
    _amount.removeListener(_typed);
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final setup = widget.setup;
    final editing = _editing;
    if (editing == null) {
      return _NoFundedBalance(onEvent: widget.onEvent);
    }
    final currency = editing.draft.market.currency;
    final frequencies = {
      for (final frequency in DcaBuyFrequency.values) frequency.name,
    };
    // Prototype `ex-dca-amount`: over the balance, the amount turns red,
    // says so under the balance line, and Next waits.
    final shortfall = switch (checkAmount(
      dcaAmountPolicy,
      editing.draft,
      editing.quote,
      editing.context,
    )) {
      AmountCheckShortfall(:final available) => available,
      _ => null,
    };
    final error = switch ((editing.problem, shortfall)) {
      (final problem?, _) => problem.toTranslated(context, currency.code),
      (null, final available?) => context.loc.exchangeAmountOverBalance(
        context.formatExchangeBalance(available, currency.code),
      ),
      _ => null,
    };
    return ExchangeAmountPage(
      title: context.loc.exchangeRecurringBuyTitle,
      onBack: () => widget.onEvent(const DcaBackPressed()),
      amount: ExchangeAmountField(
        editing: editing,
        unit: BitcoinUnit.sats,
        controller: _amount,
        focusNode: _focus,
        onFlip: null,
        onCurrencyTap: null,
        error: error != null,
      ),
      // Prototype `ex-dca-amount`: the balance it is paid from under the
      // amount, then how often, right below it.
      caption: ExchangeRecurringBuyCaption(
        error: error,
        frequencies: frequencies,
        selected: setup.frequency.name,
        frequencyLabel: (name) =>
            dcaFrequencyLabel(context, DcaBuyFrequency.values.byName(name)),
        onFrequency: (name) {
          FocusManager.instance.primaryFocus?.unfocus();
          widget.onEvent(
            DcaFrequencyPicked(DcaBuyFrequency.values.byName(name)),
          );
        },
      ),
      rows: [
        ExchangeOrderBalanceChoice<String>(
          role: ExchangeOrderBalanceRole.payWith,
          segmentWhenFew: true,
          value: currency.code,
          choices: [
            for (final market in amountMarkets(
              dcaAmountPolicy,
              editing.context,
            ))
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
              widget.onEvent(DcaAmountChanged(AmountMarketChosen(market)));
            }
          },
        ),
      ],
      notices: [
        if (editing.quote case RateFailed(:final problem))
          ExchangeAmountProblem(problem.toTranslated(context)),
      ],
      actionLabel: context.loc.dcaSetupContinue,
      onAction: shortfall != null
          ? null
          : () => widget.onEvent(const DcaContinuePressed()),
      secondaryActions: [
        if (editing.quote is RateFailed)
          BullButton.secondary(
            label: context.loc.retry,
            onPressed: () => widget.onEvent(
              const DcaAmountChanged(AmountRateRetryPressed()),
            ),
          ),
      ],
    );
  }
}

/// No balance can fund a recurring buy: the user funds the account and
/// comes back to the flow, which reads the account again.
class _NoFundedBalance extends StatelessWidget {
  const _NoFundedBalance({required this.onEvent});

  final void Function(DcaFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) => ExchangeUnfundedBuyPage(
    recurring: true,
    onBack: () => onEvent(const DcaBackPressed()),
    onFund: () => unawaited(
      context
          .push<void>(FundExchangeRoute.fundExchange.path)
          .then((_) => onEvent(const DcaFundingReturned())),
    ),
  );
}
