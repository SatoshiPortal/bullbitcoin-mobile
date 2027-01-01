import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/spend_options_section.dart';
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart'
    show exchangeDetailsBitcoin, exchangeDetailsFiat;
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountHero;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/widgets.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The confirm page of a quoted sale: what it pays, from which wallet, and how
/// the bitcoin is sent.
class SellReviewView extends StatelessWidget {
  final Order order;
  final QuoteStatus status;
  final PayinSource source;

  /// Who or what the fiat goes to.
  final List<Widget> payoutRows;
  final BitcoinUnit unit;
  final SpendOptionsState spend;
  final Stream<SpendOptionsState> spendChanges;
  final SpendOptionsState Function() currentSpend;
  final void Function(SpendOptionsEvent event) onSpend;
  final VoidCallback onConfirm;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  const SellReviewView({
    super.key,
    required this.order,
    required this.status,
    required this.source,
    required this.payoutRows,
    required this.unit,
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
    final spendOptions = SpendOptionsSection(
      reviewRate: payinReviewRate(context, order),
      spend: spend,
      changes: spendChanges,
      current: currentSpend,
      labels: (
        feePriority: context.loc.sellFeePriority,
        fastest: context.loc.sellFastest,
        networkFees: context.loc.sellSendPaymentNetworkFees,
        advancedSettings: context.loc.sellAdvancedSettings,
        replaceByFee: context.loc.sellReplaceByFeeActivated,
        selectCoins: context.loc.sellSelectCoinsManually,
        feesUnavailable: context.loc.sellErrorFeesUnavailable,
      ),
      payjoinOffered: payjoinOffered(order, source),
      amountSat: payinAmountSat(order),
      exchangeRate: payinExchangeRate(order),
      fiatCurrency: order.payoutCurrency,
      onEvent: onSpend,
    );
    return QuoteReviewView(
      title: context.loc.exchangeSellTitle,
      rows: const [],
      orderReference: order.orderNumber.toString(),
      // Prototype `ex-sell-pay`: what the sale pays, for the bitcoin
      // sent.
      hero: BullAmountHero(
        amount: exchangeDetailsFiat(
          context,
          order.payoutAmount,
          order.payoutCurrency,
        ),
        unit: null,
        fiat: context.loc.exchangeReviewFor(
          '${exchangeDetailsBitcoin(context, order.payinAmount, unit: unit)} ${unit.code}',
        ),
      ),
      total: (
        label: context.loc.exchangeYouSend,
        value: exchangeDetailsBitcoin(context, order.payinAmount, unit: unit),
        unit: unit.code,
      ),
      confirmLabel: context.loc.exchangeSendAndSell,
      deadline: order.confirmationDeadline,
      refreshLabel: context.loc.exchangePriceHeldFor,
      links: spendOptions.links,
      afterTotal: spendOptions.payjoin,
      details: [
        ?payinDepositRow(
          context,
          label: context.loc.sellDepositAddress,
          order: order,
          source: source,
        ),
        ...payoutRows,
        payinWalletRow(
          context,
          label: context.loc.sellPayFromWallet,
          source: source,
          secureBitcoinWallet: context.loc.sellSecureBitcoinWallet,
          instantPayments: context.loc.sellInstantPayments,
        ),
        if (spendOptions.hasRows) spendOptions,
      ],
      status: status,
      canConfirm: spendOptionsChosen(spend) is SpendChosen,
      onConfirm: onConfirm,
      onRetry: onRetry,
      onBack: onBack,
    );
  }
}
