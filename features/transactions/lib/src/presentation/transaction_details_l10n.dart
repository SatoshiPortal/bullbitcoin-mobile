import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsTitle;
import 'package:flutter/widgets.dart';

import '../domain/transaction_payment_projection.dart' show DetailsQualifier;
import 'order_l10n.dart';
import 'transaction_details_model.dart';
import 'transactions_localizations_x.dart';

extension TransactionDetailsCopy on TransactionDetailsModel {
  TransactionDetailsTitle detailsTitle(BuildContext context) => switch (title) {
    DetailsTitle.bitcoinPayment => const .kind(.bitcoinPayment),
    DetailsTitle.liquidPayment => const .kind(.liquidPayment),
    DetailsTitle.incomingPayment => const .kind(.incomingPayment),
    DetailsTitle.sent => const .kind(.sent),
    DetailsTitle.received => const .kind(.received),
    DetailsTitle.transfer => const .kind(.transfer),
    DetailsTitle.transferRefunded => const .kind(.transferRefunded),
    DetailsTitle.refund => const .kind(.refund),
    DetailsTitle.lightningPayment => const .kind(.lightningPayment),
    DetailsTitle.lightningReceive => const .kind(.lightningReceive),
    DetailsTitle.sentViaLightning => const .kind(.sentViaLightning),
    DetailsTitle.payjoinRequest => const .kind(.payjoinRequest),
    DetailsTitle.payjoinPaused => const .kind(.payjoinPaused),
    DetailsTitle.payjoinExpired => const .kind(.payjoinExpired),
    DetailsTitle.payjoinSent => const .kind(.payjoinSent),
    DetailsTitle.payjoinReceived => const .kind(.payjoinReceived),
    DetailsTitle.bitcoinPurchase => const .kind(.bitcoinPurchase),
    DetailsTitle.bitcoinBuyExpired => const .kind(.bitcoinBuyExpired),
    DetailsTitle.boughtBitcoin => const .kind(.boughtBitcoin),
    DetailsTitle.bitcoinSale => const .kind(.bitcoinSale),
    DetailsTitle.soldBitcoin => const .kind(.soldBitcoin),
    DetailsTitle.exchangeOrder => switch (transaction?.order?.typeLabel(
      context,
    )) {
      final label? => TransactionDetailsTitle.text(label),
      null => const .kind(.exchangeOrder),
    },
    null => const .kind(.generic),
  };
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
