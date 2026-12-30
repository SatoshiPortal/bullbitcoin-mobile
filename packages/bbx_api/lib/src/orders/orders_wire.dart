import 'package:bbx_api/src/bbx_failure.dart';
import 'package:bbx_api/src/bbx_format_exception.dart';
import 'package:bbx_api/src/json.dart';
import 'package:bbx_api/src/orders/order_limits.dart';
import 'package:bbx_api/src/orders/order_stats.dart';
import 'package:bbx_api/src/orders/order_summary.dart';
import 'package:primitives/primitives.dart';

OrderLimits parseOrderLimits(Map<String, dynamic> json) {
  final limits = read<Map<String, dynamic>?>(json['limits'], 'limits');
  return OrderLimits(
    minimum: read<num?>(json['min'], 'min'),
    maximum: read<num?>(json['max'], 'max'),
    currencyLimits: limits == null
        ? const []
        : [
            for (final MapEntry(:key, :value) in limits.entries)
              OrderCurrencyLimits(
                currencyCode: key,
                values: [
                  for (final limit in read<List<dynamic>>(value, 'limits'))
                    read<num>(limit, 'limits'),
                ],
              ),
          ],
  );
}

OrderStatsReport parseOrderStatsReport(Map<String, dynamic> json) {
  final asOf = DateTime.tryParse(read<String>(json['asOf'], 'asOf'));
  if (asOf == null) throw const BbxFormatException('invalid asOf');
  return OrderStatsReport(
    orderStats: parseOrderStats(
      read<Map<String, dynamic>>(json['orderStats'], 'orderStats'),
    ),
    billerStats: parseBillerStats(
      read<Map<String, dynamic>>(json['billerStats'], 'billerStats'),
    ),
    asOf: asOf,
  );
}

OrderStats parseOrderStats(Map<String, dynamic> json) {
  List<CurrencyAmount> amounts(String field) =>
      readList(json[field], field, parseCurrencyAmount);
  return OrderStats(
    bitcoinBuyVolume: amounts('bitcoinBuyVolume'),
    bitcoinBuyTradeCount: amounts('bitcoinBuyTradeCount'),
    averageBitcoinBuyPrice: amounts('averageBitcoinBuyPrice'),
    bitcoinSellVolume: amounts('bitcoinSellVolume'),
    bitcoinSellTradeCount: amounts('bitcoinSellTradeCount'),
    averageBitcoinSellPrice: amounts('averageBitcoinSellPrice'),
    totalBitcoinTradingVolume: amounts('totalBitcoinTradingVolume'),
    buySellRatio: read<String?>(json['buySellRatio'], 'buySellRatio') ?? '0:0',
  );
}

CurrencyAmount parseCurrencyAmount(Map<String, dynamic> json) => CurrencyAmount(
  currency: read<String>(json['currency'], 'currency'),
  value: read<num>(json['value'], 'value').toDouble(),
);

BillerStats parseBillerStats(Map<String, dynamic> json) => BillerStats(
  currency: read<String?>(json['currency'], 'currency') ?? '',
  stats: readList(json['stats'], 'stats', parseBillerStat),
);

BillerStat parseBillerStat(Map<String, dynamic> json) => BillerStat(
  billerName: read<String?>(json['billerName'], 'billerName') ?? '',
  billerCode: read<String?>(json['billerCode'], 'billerCode') ?? '',
  totalAmount:
      read<num?>(json['totalAmount'], 'totalAmount')?.toDouble() ?? 0.0,
  tradeCount: read<int?>(json['tradeCount'], 'tradeCount') ?? 0,
);

OrderSummary parseOrderSummary(Map<String, dynamic> json) {
  String? string(String field) => read<String?>(json[field], field);
  double? number(String field) => read<num?>(json[field], field)?.toDouble();
  Map<String, dynamic>? object(String field) =>
      read<Map<String, dynamic>?>(json[field], field);

  final message = object('message');
  final payinAmountChanged = object('payinAmountChanged');
  final payjoinDetails = object('payjoinDetails');
  return OrderSummary(
    orderId: read<String>(json['orderId'], 'orderId'),
    orderType: read<String>(json['orderType'], 'orderType'),
    orderSubtype: string('orderSubtype'),
    orderNumber: read<int>(json['orderNumber'], 'orderNumber'),
    exchangeRateAmount: number('exchangeRateAmount'),
    exchangeRateCurrency: string('exchangeRateCurrency'),
    indexRateAmount: number('indexRateAmount'),
    indexRateCurrency: string('indexRateCurrency'),
    payinAmount: number('payinAmount'),
    payinCurrency: string('payinCurrency'),
    payoutAmount: number('payoutAmount'),
    payoutCurrency: string('payoutCurrency'),
    orderStatus: string('orderStatus'),
    payinStatus: string('payinStatus'),
    payoutStatus: string('payoutStatus'),
    scheduledPayoutTime: string('scheduledPayoutTime'),
    createdAt: read<String>(json['createdAt'], 'createdAt'),
    completedAt: string('completedAt'),
    message: message == null ? null : parseOrderMessage(message),
    sentAt: string('sentAt'),
    payinMethod: string('payinMethod'),
    payoutMethod: string('payoutMethod'),
    triggerType: string('triggerType'),
    confirmationDeadline: string('confirmationDeadline'),
    bitcoinTransactionId: string('bitcoinTransactionId'),
    lnUrl: string('lnUrl'),
    lightningVoucherExpiresAt: string('lightningVoucherExpiresAt'),
    isPPBitcoinOutUpdatable: read<bool?>(
      json['isPPBitcoinOutUpdatable'],
      'isPPBitcoinOutUpdatable',
    ),
    payinAmountChanged: payinAmountChanged == null
        ? null
        : parseOrderPayinAmountChanged(payinAmountChanged),
    lightningInvoice: string('lightningInvoice'),
    bitcoinAddress: string('bitcoinAddress'),
    liquidAddress: string('liquidAddress'),
    liquidTransactionId: string('liquidTransactionId'),
    lightningAddress: string('lightningAddress'),
    beneficiaryName: string('beneficiaryName'),
    beneficiaryLabel: string('beneficiaryLabel'),
    beneficiaryAccountNumber: string('beneficiaryAccountNumber'),
    beneficiaryETransferAddress: string('beneficiaryETransferAddress'),
    securityQuestion: string('securityQuestion'),
    securityAnswer: string('securityAnswer'),
    paymentDescription: string('paymentDescription'),
    unbatchedBuyOnchainFees: number('unbatchedBuyOnchainFees'),
    bip21URI: string('bip21URI'),
    payjoinDetails: payjoinDetails == null
        ? null
        : parseOrderPayjoinDetails(payjoinDetails),
    referenceNumber: string('referenceNumber'),
    originName: string('originName'),
    originCedula: string('originCedula'),
    claveDeRastreo: string('claveDeRastreo'),
    cepLink: string('cepLink'),
  );
}

OrderMessage parseOrderMessage(Map<String, dynamic> json) => OrderMessage(
  code: json['code']?.toString(),
  message: json['message']?.toString(),
);

OrderPayinAmountChanged parseOrderPayinAmountChanged(
  Map<String, dynamic> json,
) => OrderPayinAmountChanged(
  requestedAmount: read<num?>(
    json['requestedAmount'],
    'requestedAmount',
  )?.toDouble(),
  receivedAmount: read<num?>(
    json['receivedAmount'],
    'receivedAmount',
  )?.toDouble(),
);

OrderPayjoinDetails parseOrderPayjoinDetails(Map<String, dynamic> json) =>
    OrderPayjoinDetails(txid: read<String?>(json['txid'], 'txid'));

/// Decodes a wire JSON map into an [OrderSummary], returning a typed format
/// failure instead of throwing internal protocol exceptions.
Result<OrderSummary, BbxResponseFormatFailure> decodeOrderSummary(
  Map<String, dynamic> json,
) {
  try {
    return Ok(parseOrderSummary(json));
  } on BbxFormatException catch (e) {
    return Err(BbxResponseFormatFailure(e.reason));
  }
}

/// Encodes an [OrderSummary] into a wire-compatible JSON map.
Map<String, Object?> encodeOrderSummary(OrderSummary s) => {
  'orderId': s.orderId,
  'orderType': s.orderType,
  if (s.orderSubtype != null) 'orderSubtype': s.orderSubtype,
  'orderNumber': s.orderNumber,
  if (s.exchangeRateAmount != null) 'exchangeRateAmount': s.exchangeRateAmount,
  if (s.exchangeRateCurrency != null)
    'exchangeRateCurrency': s.exchangeRateCurrency,
  if (s.indexRateAmount != null) 'indexRateAmount': s.indexRateAmount,
  if (s.indexRateCurrency != null) 'indexRateCurrency': s.indexRateCurrency,
  if (s.payinAmount != null) 'payinAmount': s.payinAmount,
  if (s.payinCurrency != null) 'payinCurrency': s.payinCurrency,
  if (s.payoutAmount != null) 'payoutAmount': s.payoutAmount,
  if (s.payoutCurrency != null) 'payoutCurrency': s.payoutCurrency,
  if (s.orderStatus != null) 'orderStatus': s.orderStatus,
  if (s.payinStatus != null) 'payinStatus': s.payinStatus,
  if (s.payoutStatus != null) 'payoutStatus': s.payoutStatus,
  if (s.scheduledPayoutTime != null)
    'scheduledPayoutTime': s.scheduledPayoutTime,
  'createdAt': s.createdAt,
  if (s.completedAt != null) 'completedAt': s.completedAt,
  if (s.message case final msg?)
    'message': {
      if (msg.code != null) 'code': msg.code,
      if (msg.message != null) 'message': msg.message,
    },
  if (s.sentAt != null) 'sentAt': s.sentAt,
  if (s.payinMethod != null) 'payinMethod': s.payinMethod,
  if (s.payoutMethod != null) 'payoutMethod': s.payoutMethod,
  if (s.triggerType != null) 'triggerType': s.triggerType,
  if (s.confirmationDeadline != null)
    'confirmationDeadline': s.confirmationDeadline,
  if (s.bitcoinTransactionId != null)
    'bitcoinTransactionId': s.bitcoinTransactionId,
  if (s.lnUrl != null) 'lnUrl': s.lnUrl,
  if (s.lightningVoucherExpiresAt != null)
    'lightningVoucherExpiresAt': s.lightningVoucherExpiresAt,
  if (s.isPPBitcoinOutUpdatable != null)
    'isPPBitcoinOutUpdatable': s.isPPBitcoinOutUpdatable,
  if (s.payinAmountChanged case final changed?)
    'payinAmountChanged': {
      if (changed.requestedAmount != null)
        'requestedAmount': changed.requestedAmount,
      if (changed.receivedAmount != null)
        'receivedAmount': changed.receivedAmount,
    },
  if (s.lightningInvoice != null) 'lightningInvoice': s.lightningInvoice,
  if (s.bitcoinAddress != null) 'bitcoinAddress': s.bitcoinAddress,
  if (s.liquidAddress != null) 'liquidAddress': s.liquidAddress,
  if (s.liquidTransactionId != null)
    'liquidTransactionId': s.liquidTransactionId,
  if (s.lightningAddress != null) 'lightningAddress': s.lightningAddress,
  if (s.beneficiaryName != null) 'beneficiaryName': s.beneficiaryName,
  if (s.beneficiaryLabel != null) 'beneficiaryLabel': s.beneficiaryLabel,
  if (s.beneficiaryAccountNumber != null)
    'beneficiaryAccountNumber': s.beneficiaryAccountNumber,
  if (s.beneficiaryETransferAddress != null)
    'beneficiaryETransferAddress': s.beneficiaryETransferAddress,
  if (s.securityQuestion != null) 'securityQuestion': s.securityQuestion,
  if (s.securityAnswer != null) 'securityAnswer': s.securityAnswer,
  if (s.paymentDescription != null) 'paymentDescription': s.paymentDescription,
  if (s.unbatchedBuyOnchainFees != null)
    'unbatchedBuyOnchainFees': s.unbatchedBuyOnchainFees,
  if (s.bip21URI != null) 'bip21URI': s.bip21URI,
  if (s.payjoinDetails case final details?)
    'payjoinDetails': {if (details.txid != null) 'txid': details.txid},
  if (s.referenceNumber != null) 'referenceNumber': s.referenceNumber,
  if (s.originName != null) 'originName': s.originName,
  if (s.originCedula != null) 'originCedula': s.originCedula,
};
