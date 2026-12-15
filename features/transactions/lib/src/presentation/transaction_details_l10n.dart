import 'package:flutter/widgets.dart';

import '../domain/transaction_payment_projection.dart' show DetailsQualifier;
import 'order_l10n.dart';
import 'transaction_details_model.dart';
import 'transactions_localizations_x.dart';

extension TransactionDetailsCopy on TransactionDetailsModel {
  String titleText(BuildContext context) {
    final loc = context.loc;
    return switch (title) {
      DetailsTitle.bitcoinPayment => loc.txDetailsBitcoinPayment,
      DetailsTitle.liquidPayment => loc.txDetailsLiquidPayment,
      DetailsTitle.incomingPayment => loc.txDetailsIncomingPayment,
      DetailsTitle.sent => loc.txDetailsSent,
      DetailsTitle.received => loc.txDetailsReceived,
      DetailsTitle.transfer => loc.txDetailsTransfer,
      DetailsTitle.transferRefunded => loc.txDetailsTransferRefunded,
      DetailsTitle.refund => loc.txDetailsRefund,
      DetailsTitle.lightningPayment => loc.txDetailsLightningPayment,
      DetailsTitle.lightningReceive => loc.txDetailsLightningReceive,
      DetailsTitle.sentViaLightning => loc.txDetailsSentViaLightning,
      DetailsTitle.payjoinRequest => loc.txDetailsPayjoinRequest,
      DetailsTitle.payjoinPaused => loc.txDetailsPayjoinPaused,
      DetailsTitle.payjoinExpired => loc.txDetailsPayjoinExpired,
      DetailsTitle.payjoinSent => loc.txDetailsPayjoinSent,
      DetailsTitle.payjoinReceived => loc.txDetailsPayjoinReceived,
      DetailsTitle.bitcoinPurchase => loc.txDetailsBitcoinPurchase,
      DetailsTitle.bitcoinBuyExpired => loc.txDetailsBitcoinBuyExpired,
      DetailsTitle.boughtBitcoin => loc.txDetailsBoughtBitcoin,
      DetailsTitle.bitcoinSale => loc.txDetailsBitcoinSale,
      DetailsTitle.soldBitcoin => loc.txDetailsSoldBitcoin,
      DetailsTitle.exchangeOrder =>
        transaction?.order?.typeLabel(context) ?? loc.txDetailsExchangeOrder,
      null => loc.transactionDetailTitle,
    };
  }
}

extension DetailsQualifierL10n on DetailsQualifier {
  String displayName(BuildContext context) {
    final loc = context.loc;
    return switch (this) {
      DetailsQualifier.expectedCredit => loc.txDetailsExpectedCredit,
      DetailsQualifier.destinationCredit => loc.txDetailsDestinationCredit,
      DetailsQualifier.destinationQuoteRefundPending =>
        loc.txDetailsDestinationQuoteRefundPending,
      DetailsQualifier.refundCredit => loc.txDetailsRefundCredit,
      DetailsQualifier.fundingSent => loc.txDetailsFundingSent,
      DetailsQualifier.fundingRefundPending =>
        loc.txDetailsFundingRefundPending,
      DetailsQualifier.requested => loc.txDetailsRequested,
      DetailsQualifier.requestExpired => loc.txDetailsRequestExpired,
      DetailsQualifier.notFundedExpired => loc.txDetailsNotFundedExpired,
    };
  }
}
