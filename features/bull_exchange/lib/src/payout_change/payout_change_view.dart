import 'package:address_view/payment_destination.dart';
import 'package:bull_exchange/src/buy/buy_payout_method_label.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyInvoiceProblem, BuyPayoutOwner, BuyPayoutWallet, buyInvoiceProblem;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_payout_destinations.dart'
    show exchangeDestinationOf;
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart'
    show exchangeDetailsBitcoin;
import 'package:bull_exchange/src/payout_change/presentation/payout_change_flow.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/widgets/exchange_bitcoin_hero.dart';
import 'package:bull_exchange/src/widgets/payout_destination_fields.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:clock/clock.dart';
import 'package:exchange/steps.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, Err, Failure, Ok;

/// Where the bought bitcoin goes instead: one of the user's wallets, or a
/// destination somewhere else.
class PayoutChangeView extends StatefulWidget {
  final PayoutChangeContext order;
  final PayoutChangeDraft draft;
  final BitcoinUnit unit;
  final bool busy;
  final String? problem;
  final void Function(PayoutChangeEvent event) onEvent;

  const PayoutChangeView({
    super.key,
    required this.order,
    required this.draft,
    required this.unit,
    required this.onEvent,
    this.busy = false,
    this.problem,
  });

  @override
  State<PayoutChangeView> createState() => _PayoutChangeViewState();
}

class _PayoutChangeViewState extends State<PayoutChangeView> {
  String _text = '';
  Failure? _refusal;

  void _edit({
    BuyPayoutWallet? wallet,
    Destination? entered,
    BuyPayoutOwner? owner,
  }) => widget.onEvent(
    PayoutChangeEdited(
      PayoutChangeDraft(
        wallet: wallet,
        entered: entered,
        owner: owner ?? widget.draft.owner,
      ),
    ),
  );

  String _amount(int sats) {
    final amount = exchangeDetailsBitcoin(
      context,
      ConvertAmount.satsToBtc(sats),
      unit: widget.unit,
    );
    return '$amount ${widget.unit.code}';
  }

  String? _problem(BuildContext context) => switch (buyInvoiceProblem(
    widget.draft.entered,
    widget.order.order,
    clock.now(),
  )) {
    null => widget.problem,
    BuyInvoiceProblem.amountDiffers => context.loc.payoutChangeInvoiceAmount(
      _amount(widget.order.amountSat),
    ),
    BuyInvoiceProblem.expired => context.loc.buyInvoiceExpired,
  };

  Future<void> _confirm() async {
    final loc = context.loc;
    final PayoutChangeDraft(:wallet, :entered) = widget.draft;
    final amount = _amount(widget.order.amountSat);
    final confirmed = await BullConfirmSheet.show(
      context: context,
      title: loc.payoutChangeConfirmTitle,
      message: entered is DestinationInvoice
          ? loc.payoutChangeConfirmInvoice(amount)
          : loc.payoutChangeConfirmMessage(
              amount,
              wallet?.displayLabel(context) ?? entered?.address ?? '',
            ),
      cancelLabel: loc.cancel,
      confirmLabel: loc.payoutChangeConfirm,
    );
    if (confirmed && mounted) {
      widget.onEvent(PayoutChangeSubmitted(clock.now()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final PayoutChangeView(:order, :draft, :busy) = widget;
    final problem = _problem(context);
    final ready = canSubmitPayout(
      PayoutChangeEditing(order, draft, resolving: busy),
      clock.now(),
    );
    return BullPageShell(
      title: loc.payoutChangeTitle,
      onBack: () => widget.onEvent(const PayoutChangeBackPressed()),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExchangeBitcoinHero(btc: order.order.payoutAmount, unit: widget.unit),
          const Gap(BullSpacing.lg),
          PayoutDestinationFields(
            wallets: order.wallets,
            selected: draft.wallet,
            text: _text,
            owner: draft.asksOwner ? draft.owner : null,
            refusal: _refusal,
            enabled: !busy,
            onWallet: (wallet) {
              if (wallet?.walletId == draft.wallet?.walletId) return;
              _type('');
              _edit(wallet: wallet);
            },
            onText: (text) {
              _type(text);
              _edit();
            },
            onValidated: _validated,
            onOwner: (owner) => _edit(entered: draft.entered, owner: owner),
          ),
          if (problem != null) ...[
            const Gap(BullSpacing.sm),
            ExchangeAmountProblem(problem),
          ],
        ],
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: loc.continueButton,
          onPressed: ready ? _confirm : null,
        ),
      ),
    );
  }

  void _type(String text) => setState(() {
    _text = text;
    _refusal = null;
  });

  void _validated(PaymentDestination? parsed) {
    if (_text.trim().isEmpty) return;
    switch (exchangeDestinationOf(
      parsed,
      isTestnet: widget.order.order.isTestnet,
    )) {
      case Ok(:final value):
        _edit(entered: value);
      case Err(:final failure):
        setState(() => _refusal = failure);
    }
  }
}
