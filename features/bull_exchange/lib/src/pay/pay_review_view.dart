import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/spend_options_section.dart';
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart'
    show exchangeDetailsBitcoin, exchangeDetailsFiat;
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountHero, BullAmountScope, BullDetailsTableItem;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/widgets.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The confirm page of a quoted payment: what it pays, from which wallet, and how
/// the bitcoin is sent.
class PayReviewView extends StatelessWidget {
  final Order order;
  final QuoteStatus status;
  final PayinSource source;

  /// Who or what the fiat goes to.
  final List<Widget> payoutRows;
  final SpendOptionsState spend;
  final Stream<SpendOptionsState> spendChanges;
  final SpendOptionsState Function() currentSpend;
  final void Function(SpendOptionsEvent event) onSpend;
  final VoidCallback onConfirm;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  const PayReviewView({
    super.key,
    required this.order,
    required this.status,
    required this.source,
    required this.payoutRows,
    required this.spend,
    required this.spendChanges,
    required this.currentSpend,
    required this.onSpend,
    required this.onConfirm,
    required this.onRetry,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final unit =
        BullAmountScope.maybeOf(context)?.snapshot.unit ?? BitcoinUnit.sats;
    // The exchange rate folds under "See trade details" instead
    // of riding on the fee row.
    final spendOptions = SpendOptionsSection(
      spend: spend,
      changes: spendChanges,
      current: currentSpend,
      labels: (
        feePriority: context.loc.payFeePriority,
        fastest: context.loc.payFastest,
        networkFees: context.loc.payNetworkFees,
        advancedSettings: context.loc.payAdvancedSettings,
        replaceByFee: context.loc.payRbfActivated,
        selectCoins: context.loc.paySelectCoinsManually,
        feesUnavailable: context.loc.payErrorFeesUnavailable,
      ),
      payjoinOffered: payjoinOffered(order, source),
      amountSat: payinAmountSat(order),
      exchangeRate: payinExchangeRate(order),
      fiatCurrency: order.payoutCurrency,
      onEvent: onSpend,
    );
    // No bar title: the amount hero heads the review.
    return QuoteReviewView(
      rows: const [],
      orderReference: order.orderNumber.toString(),
      // Prototype `ex-pay-review`: what the recipient gets; the
      // recipient's rows follow.
      hero: BullAmountHero(
        amount: exchangeDetailsFiat(
          context,
          order.payoutAmount,
          order.payoutCurrency,
        ),
        unit: null,
      ),
      // Prototype `ex-pay-review`: who is paid and how, the
      // network fee and payjoin, then what is sent as the last
      // line; the rest folds under "See trade details".
      details: [
        ...payoutRows,
        if (spendOptions.hasRows) spendOptions,
        ?spendOptions.payjoin,
      ],
      total: (
        label: context.loc.exchangeYouSend,
        value: exchangeDetailsBitcoin(context, order.payinAmount, unit: unit),
        unit: unit.code,
      ),
      confirmLabel: context.loc.exchangePayAmount(
        exchangeDetailsFiat(context, order.payoutAmount, order.payoutCurrency),
      ),
      deadline: order.confirmationDeadline,
      refreshLabel: context.loc.exchangePriceHeldFor,
      links: spendOptions.links,
      tradeDetails: [
        if (payinReviewRate(context, order) case (final label, final value))
          BullDetailsTableItem(
            label: label,
            displayValue: value,
            mutedLabel: true,
            singleLineLabel: true,
          ),
      ],
      status: status,
      canConfirm: spendOptionsChosen(spend) is SpendChosen,
      onConfirm: onConfirm,
      onRetry: onRetry,
      onBack: onBack,
    );
  }
}
