import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/review_details.dart';
import 'package:bull_exchange/src/payin/views/quote_review_view.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_bitcoin_hero.dart';
import 'package:bull_ui/bull_ui.dart' show BullDetailsTableItem;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeQuoteReviewValue;
import 'package:flutter/widgets.dart';
import 'package:primitives/primitives.dart';

/// The confirm page of a quoted purchase.
class BuyReviewView extends StatelessWidget {
  final BuyOrder order;
  final QuoteStatus status;
  final BuyReviewNotice? notice;
  final BitcoinUnit unit;

  /// Where the bitcoin goes.
  final String sendTo;

  /// The payout address, when it is shown.
  final ({BtcNetwork rail, String address})? address;

  /// The recipient's name, when the payout is not to the user's own wallet.
  final String? payee;
  final bool confirming;
  final VoidCallback onConfirm;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  const BuyReviewView({
    super.key,
    required this.order,
    required this.status,
    required this.unit,
    required this.sendTo,
    required this.onConfirm,
    required this.onRetry,
    required this.onBack,
    this.notice,
    this.address,
    this.payee,
    this.confirming = false,
  });

  @override
  Widget build(BuildContext context) => QuoteReviewView(
    title: context.loc.buyConfirmTitle,
    rows: _rows(context),
    orderReference: order.orderNumber.toString(),
    hero: ExchangeBitcoinHero(
      btc: order.payoutAmount,
      unit: unit,
      fiat: context.loc.exchangeReviewFor(
        FormatAmount.fiat(order.payinAmount, order.payinCurrency),
      ),
    ),
    total: (
      label: context.loc.buyConfirmYouPay,
      value: FormatAmount.fiatMagnitude(order.payinAmount),
      unit: order.payinCurrency,
    ),
    confirmLabel: context.loc.exchangeBuyTitle,
    deadline: order.confirmationDeadline,
    refreshLabel: context.loc.exchangePriceHeldFor,
    notice: switch (notice) {
      null => null,
      BuyQuoteLapsed() => context.loc.buyQuoteExpiredError,
      BuyConfirmNotApplied(:final problem) => problem.toTranslated(context),
      BuyConfirmGateRefused(:final refusal) => refusal.toTranslated(context),
      BuyInvoiceUnpayable(problem: BuyInvoiceProblem.expired) =>
        context.loc.buyInvoiceExpired,
      BuyInvoiceUnpayable(problem: BuyInvoiceProblem.amountDiffers) =>
        context.loc.buyInvoiceAmountDiffers,
    },
    details: [
      if (payee case final name?)
        BullDetailsTableItem(
          label: context.loc.payRecipientName,
          displayValue: name,
          mutedLabel: true,
        ),
      if (address case (rail: BtcNetwork.lightning, :final address))
        reviewLightningRow(
          context,
          address.contains('@')
              ? context.loc.exchangeDcaAddressLabelLightning
              : context.loc.buyLightningInvoice,
          address,
        )
      else if (address case (:final rail, :final address))
        reviewAddressRow(
          context,
          rail == BtcNetwork.liquid
              ? context.loc.exchangeDcaAddressLabelLiquid
              : context.loc.exchangeDcaAddressLabelBitcoin,
          address,
          rail == BtcNetwork.liquid
              ? (order.isTestnet
                    ? LiquidNetwork.testnet
                    : LiquidNetwork.mainnet)
              : (order.isTestnet
                    ? BitcoinNetwork.testnet
                    : BitcoinNetwork.mainnet),
        ),
    ],
    status: status,
    canConfirm: !confirming,
    onConfirm: onConfirm,
    onRetry: onRetry,
    onBack: onBack,
  );

  /// The price, the balance that pays and where the bitcoin goes (prototype
  /// `ex-buy-review`); the total follows them.
  List<ExchangeQuoteReviewValue> _rows(BuildContext context) {
    final rate =
        order.exchangeRateAmount ??
        (order.payoutAmount > 0 ? order.payinAmount / order.payoutAmount : 0.0);
    final currency = FiatCurrency.values
        .where((currency) => currency.code == order.payinCurrency)
        .firstOrNull;
    return [
      (
        label: context.loc.buyConfirmBitcoinPrice,
        value: FormatAmount.fiatMagnitude(rate),
        unit: order.exchangeRateCurrency ?? order.payinCurrency,
      ),
      if (order.payinMethod.isBalance && currency != null)
        (
          label: context.loc.exchangePayWith,
          value: reviewBalanceLabel(context, currency),
          unit: null,
        ),
      (label: context.loc.exchangeSendTo, value: sendTo, unit: null),
    ];
  }
}
