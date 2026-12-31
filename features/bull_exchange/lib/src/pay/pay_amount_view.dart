import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/pay/presentation/pay_flow.dart';
import 'package:bull_exchange/src/payin/payin_funds.dart';
import 'package:bull_exchange/src/payin/views/payin_source_row.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton, BullInputText;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAmountCaption, ExchangeAmountPage, ExchangeOrderAccountCaption;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The amount step of the pay flow while it is editing: the recipient's
/// currency, the wallet or outside rail that pays, and a description. The
/// step checks the amount on Continue.
class PayAmountView extends StatefulWidget {
  const PayAmountView({
    super.key,
    required this.open,
    required this.recipient,
    required this.editing,
    required this.source,
    this.funds = const PayinFundsNotChecked(),
    required this.onEvent,
  });

  final PayOpen open;

  /// Who is paid: the title names them, the caption their rail and account.
  final ReadyRecipient recipient;
  final AmountEditing editing;
  final PayinSource? source;

  /// The picked wallet's funds, checked on Continue.
  final PayinFunds funds;
  final void Function(PayFlowEvent event) onEvent;

  @override
  State<PayAmountView> createState() => _PayAmountViewState();
}

class _PayAmountViewState extends State<PayAmountView> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.editing.draft.text,
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.editing.draft.description,
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _amount.addListener(_typed);
    _description.addListener(_described);
    // Prototype `ex-pay-amount`: the keypad is up from the start, so an
    // empty amount opens the number keyboard.
    if (widget.editing.draft.text.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(PayAmountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final draft = widget.editing.draft;
    if (draft.text != _amount.text) _amount.text = draft.text;
    if (draft.description != _description.text) {
      _description.text = draft.description;
    }
  }

  void _typed() {
    if (_amount.text == widget.editing.draft.text) return;
    widget.onEvent(PayAmountChanged(AmountTyped(_amount.text)));
  }

  void _described() {
    if (_description.text == widget.editing.draft.description) return;
    widget.onEvent(PayAmountChanged(AmountDescriptionTyped(_description.text)));
  }

  @override
  void dispose() {
    _amount.removeListener(_typed);
    _description.removeListener(_described);
    _amount.dispose();
    _description.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final market = editing.draft.market;
    final problem = editing.problem;
    final quote = editing.quote;
    final onRail = widget.recipient.chosen.recipient.onRail;
    final account = [
      widget.recipient.rail.label(context),
      if (onRail.accountRows case [final row, ...] when row.value.isNotEmpty)
        row.value,
    ].join(' · ');
    // As in Buy: why the amount is refused goes under it, and it turns red.
    final error = widget.funds is PayinFundsShort
        ? context.loc.exchangePayinNoFunds
        : problem?.toTranslated(context, market.currency.code);
    return ExchangeAmountPage(
      title: payTitle(context, widget.recipient),
      header: ExchangeOrderAccountCaption(account: account),
      onBack: () => widget.onEvent(const PayBackPressed()),
      // The recipient is paid in their currency.
      amount: ExchangeAmountField(
        editing: editing,
        unit: BitcoinUnit.sats,
        controller: _amount,
        focusNode: _focus,
        onFlip: null,
        error: error != null,
      ),
      caption: error == null ? null : ExchangeAmountCaption(error: error),
      rows: [
        PayinSourceRow(
          wallets: widget.open.context.wallets,
          source: widget.source,
          hint: context.loc.exchangePayWith,
          onPicked: (source) => widget.onEvent(PaySourcePicked(source)),
        ),
        BullInputText(
          controller: _description,
          value: _description.text,
          onChanged: (_) {},
          label: context.loc.payMessageOptional,
          hint: context.loc.payMessageOptional,
          semanticLabel: context.loc.payMessageOptional,
          maxLength: 140,
          showCounter: false,
        ),
      ],
      notices: [
        if (quote case RateFailed(:final problem))
          ExchangeAmountProblem(problem.toTranslated(context)),
      ],
      actionLabel: context.loc.payNext,
      actionLoading: widget.funds is PayinFundsChecking,
      onAction: widget.source == null
          ? null
          : () =>
                widget.onEvent(const PayAmountChanged(AmountContinuePressed())),
      secondaryActions: [
        if (quote is RateFailed)
          BullButton.secondary(
            label: context.loc.retry,
            uppercase: true,
            onPressed: () => widget.onEvent(
              const PayAmountChanged(AmountRateRetryPressed()),
            ),
          ),
      ],
    );
  }
}

/// "Pay Sam Lee": the pay flow's title once the recipient is known.
String payTitle(BuildContext context, ReadyRecipient recipient) =>
    switch (recipient.chosen.recipient.onRail.displayName) {
      final name? when name.isNotEmpty => context.loc.payToRecipient(name),
      _ => context.loc.payTitle,
    };
