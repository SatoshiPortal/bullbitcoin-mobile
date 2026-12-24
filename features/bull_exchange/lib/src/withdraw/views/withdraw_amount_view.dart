import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/withdraw/presentation/withdraw_flow.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullDropdown, BullPickerItem;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAmountCaption, ExchangeAmountPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The amount step of the withdraw flow while it is editing: the currency of
/// a funded balance and the fiat amount. The step checks it on Continue.
class WithdrawAmountView extends StatefulWidget {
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
  State<WithdrawAmountView> createState() => _WithdrawAmountViewState();
}

class _WithdrawAmountViewState extends State<WithdrawAmountView> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.editing.draft.text,
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _amount.addListener(_typed);
  }

  @override
  void didUpdateWidget(WithdrawAmountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = widget.editing.draft.text;
    if (text != _amount.text) _amount.text = text;
  }

  void _typed() {
    if (_amount.text == widget.editing.draft.text) return;
    widget.onEvent(WithdrawAmountChanged(AmountTyped(_amount.text)));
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
    final editing = widget.editing;
    final market = editing.draft.market;
    final balance = editing.context.balanceOf(market.currency);
    final markets = amountMarkets(
      withdrawAmountPolicy,
      widget.open.context.amountContext,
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
      onBack: () => widget.onEvent(const WithdrawBackPressed()),
      amount: ExchangeAmountField(
        editing: editing,
        unit: BitcoinUnit.sats,
        controller: _amount,
        focusNode: _focus,
        onFlip: null,
        error: error != null,
      ),
      // Prototype `ex-withdraw`: "of $120,504.84 · Max".
      caption: ExchangeAmountCaption(
        error: error,
        text: context.loc.exchangeAmountOf(
          FormatAmount.fiat(balance, market.currency.code, simpleFormat: true),
        ),
        maxLabel: context.loc.buyMax,
        onMax: balance > 0
            ? () => widget.onEvent(
                WithdrawAmountChanged(
                  AmountTyped(
                    balance.toStringAsFixed(market.currency.decimals),
                  ),
                ),
              )
            : null,
      ),
      rows: [
        BullDropdown<String>(
          caption: context.loc.exchangeSellFrom,
          sheetTitle: context.loc.exchangeSellFrom,
          // The first row: no hairline above (prototype `.list`).
          topDivider: false,
          value: market.currency.code,
          items: [
            for (final market in markets)
              BullPickerItem(
                value: market.currency.code,
                label: exchangeBalanceLabel(
                  context,
                  market.currency.code,
                  editing.context.balanceOf(market.currency),
                ),
              ),
          ],
          onChanged: (code) {
            if (ExchangeCatalog.parse(code) case KnownCurrency(:final market)) {
              widget.onEvent(WithdrawAmountChanged(AmountMarketChosen(market)));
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
          : () => widget.onEvent(
              const WithdrawAmountChanged(AmountContinuePressed()),
            ),
      secondaryActions: [
        if (quote is RateFailed)
          BullButton.secondary(
            label: context.loc.retry,
            onPressed: () => widget.onEvent(
              const WithdrawAmountChanged(AmountRateRetryPressed()),
            ),
          ),
      ],
    );
  }
}
