import 'package:bull_exchange/src/widgets/exchange_no_balance.dart';

import 'dart:async';

import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/dca/views/dca_review_view.dart'
    show dcaFrequencyLabel;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/fund_exchange_router.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullPageShell,
        BullPickerSheet,
        BullSectionHeader,
        BullSegmented,
        BullSpacing,
        Gap;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAmountCaption, ExchangeAmountPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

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

  Future<void> _pickBalance(AmountEditing editing) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final markets = amountMarkets(dcaAmountPolicy, editing.context);
    final picked = await BullBottomSheet.show<Market>(
      context: context,
      child: BullPickerSheet<Market>(
        title: context.loc.exchangePayWith,
        options: markets,
        isSelected: (market) =>
            market.currency == editing.draft.market.currency,
        label: (market) => exchangeBalanceLabel(
          context,
          market.currency.code,
          editing.context.balanceOf(market.currency),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    widget.onEvent(DcaAmountChanged(AmountMarketChosen(picked)));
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
        FormatAmount.fiat(available, currency.code, simpleFormat: true),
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
        // Prototype: tapping the currency switches the balance it is paid
        // from.
        onCurrencyTap: () => unawaited(_pickBalance(editing)),
        error: error != null,
      ),
      // Prototype `ex-dca-amount`: the balance it is paid from under the
      // amount, then how often, right below it.
      caption: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExchangeAmountCaption(
            error: error,
            text: context.loc.dcaFromBalance(
              exchangeBalanceLabel(
                context,
                currency.code,
                editing.context.balanceOf(currency),
              ),
            ),
          ),
          const Gap(BullSpacing.xl),
          BullSectionHeader(title: context.loc.exchangeHowOften),
          BullSegmented(
            items: frequencies,
            initialValue: setup.frequency?.name,
            outlined: true,
            fitLabels: true,
            labelBuilder: (name) =>
                dcaFrequencyLabel(context, DcaBuyFrequency.values.byName(name)),
            onSelected: (name) {
              FocusManager.instance.primaryFocus?.unfocus();
              widget.onEvent(
                DcaFrequencyPicked(DcaBuyFrequency.values.byName(name)),
              );
            },
          ),
        ],
      ),
      notices: [
        if (setup.frequencyMissing)
          ExchangeAmountProblem(context.loc.dcaSetupFrequencyError),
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
  Widget build(BuildContext context) => BullPageShell(
    title: context.loc.exchangeRecurringBuyTitle,
    onBack: () => onEvent(const DcaBackPressed()),
    body: const SizedBox.shrink(),
    footer: ExchangeNoBalance(
      title: context.loc.dcaSetupInsufficientBalance,
      message: context.loc.dcaSetupInsufficientBalanceMessage,
      fundLabel: context.loc.dcaSetupFundAccount,
      onFund: () => unawaited(
        context
            .push<void>(FundExchangeRoute.fundExchange.path)
            .then((_) => onEvent(const DcaFundingReturned())),
      ),
    ),
  );
}
