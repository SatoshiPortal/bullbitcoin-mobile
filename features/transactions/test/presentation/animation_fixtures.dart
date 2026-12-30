import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, Sats;
import 'package:swaps/order_swaps.dart';
import 'package:transactions/testing.dart';

const thousandSatInvoice =
    'lnbc10u1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcxcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpn65s0t';

WalletTransaction walletTx(
  String txId, {
  bool confirmed = false,
  bool incoming = false,
  bool liquid = false,
  String walletId = 'wallet',
}) => WalletTransaction(
  walletId: walletId,
  network: liquid ? LiquidNetwork.testnet : BitcoinNetwork.testnet,
  direction: incoming
      ? WalletTransactionDirection.incoming
      : WalletTransactionDirection.outgoing,
  status: confirmed
      ? WalletTransactionStatus.confirmed
      : WalletTransactionStatus.pending,
  txId: txId,
  amountSat: 1000,
  feeSat: 10,
  vsize: 140,
  inputs: const [],
  outputs: const [],
  isRbf: false,
);

OrderSwapRecord orderSwap({
  OrderSwapLocalStatus status = OrderSwapLocalStatus.payoutInProgress,
  String? sourceWalletId = 'source',
  String? destinationWalletId,
  OrderSwapNetwork input = OrderSwapNetwork.bitcoin,
  OrderSwapNetwork out = OrderSwapNetwork.liquid,
  String? payoutTxId,
  String? payinTxId = 'payin',
  Network? network,
}) => OrderSwapRecord(
  localId: 'order-swap',
  purpose: OrderSwapPurpose.transfer,
  network:
      network ??
      (input == OrderSwapNetwork.liquid ||
              (input == OrderSwapNetwork.lightning &&
                  out == OrderSwapNetwork.liquid)
          ? LiquidNetwork.testnet
          : BitcoinNetwork.testnet),
  inNetwork: input,
  outNetwork: out,
  isInAmountFixed: true,
  requestedAmountSat: BigInt.from(1000),
  sourceWalletId: sourceWalletId,
  destinationWalletId: destinationWalletId,
  destination: 'destination',
  fallback: 'fallback',
  createdAt: DateTime.utc(2026),
  localStatus: status,
  localPayinTransactionId: payinTxId,
  order: OrderSwap(
    orderId: 'server',
    orderNumber: 1,
    inNetwork: input,
    outNetwork: out,
    payinAmountSat: BigInt.from(1000),
    payoutAmountSat: BigInt.from(990),
    payinCurrency: 'BTC',
    payoutCurrency: 'L-BTC',
    payinMethod: 'bitcoin',
    payoutMethod: 'liquid',
    orderType: 'swap',
    orderStatus: 'pending',
    payinStatus: 'pending',
    payoutStatus: 'pending',
    messageCode: '',
    liquidTransactionId: out == OrderSwapNetwork.liquid ? payoutTxId : null,
    bitcoinTransactionId: out == OrderSwapNetwork.bitcoin ? payoutTxId : null,
    createdAt: DateTime.utc(2026),
    confirmationDeadline: DateTime.utc(2100),
  ),
);

PayjoinSenderSession senderSession(
  PayjoinStatus status, {
  String? txId,
  String original = 'original',
  PayjoinSpendBlockedFailure? spendFailure,
  DateTime? createdAt,
  DateTime? expiresAt,
}) => PayjoinSenderSession(
  status: status,
  uri: 'bitcoin:tb1q?pj=https://payjo.in',
  network: BitcoinNetwork.testnet,
  walletId: 'wallet',
  originalTransactionId: original,
  transactionId: txId,
  amount: Sats.fromInt(50000),
  createdAt: createdAt ?? DateTime.utc(2026),
  expiresAt: expiresAt ?? DateTime.utc(2100),
  spendFailure: spendFailure,
);

PayjoinReceiverSession receiverSession(
  PayjoinStatus status, {
  String? txId,
  String original = 'original',
  bool hasOriginal = true,
  bool hasProposal = true,
  int amountSat = 50000,
  DateTime? createdAt,
  DateTime? expiresAt,
  DateTime? fallbackAvailableAt,
}) => PayjoinReceiverSession(
  status: status,
  id: '0123456789abcdef',
  network: BitcoinNetwork.testnet,
  walletId: 'wallet',
  payjoinUri: 'bitcoin:tb1q?pj=https://payjo.in',
  hasOriginalTransaction: hasOriginal,
  hasProposal: hasProposal,
  originalTransactionId: original,
  transactionId: txId,
  amount: Sats.fromInt(amountSat),
  createdAt: createdAt ?? DateTime.utc(2026),
  expiresAt: expiresAt ?? DateTime.utc(2100),
  fallbackAvailableAt: fallbackAvailableAt,
);

BuyOrder buyOrder({
  OrderPayoutStatus payout = OrderPayoutStatus.inProgress,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
}) => Order.buy(
  orderId: 'buy',
  orderType: OrderType.buy,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 1,
  payinAmount: 100,
  payinCurrency: 'CAD',
  payoutAmount: 0.001,
  payoutCurrency: 'BTC',
  payinMethod: OrderPaymentMethod.cadBalance,
  payoutMethod: method,
  orderStatus: OrderStatus.inProgress,
  payinStatus: OrderPayinStatus.completed,
  payoutStatus: payout,
  createdAt: DateTime.utc(2026),
  environment: ExchangeEnvironment.testnet,
) as BuyOrder;

Order sellOrder({
  OrderPayinStatus payin = OrderPayinStatus.inProgress,
  OrderPayoutStatus payout = OrderPayoutStatus.inProgress,
  OrderPaymentMethod method = OrderPaymentMethod.bitcoin,
  OrderPaymentMethod payoutMethod = OrderPaymentMethod.cadBalance,
}) => Order.sell(
  orderId: 'sell',
  orderType: OrderType.sell,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 2,
  payinAmount: 0.001,
  payinCurrency: 'BTC',
  payoutAmount: 100,
  payoutCurrency: 'CAD',
  payinMethod: method,
  payoutMethod: payoutMethod,
  orderStatus: OrderStatus.inProgress,
  payinStatus: payin,
  payoutStatus: payout,
  createdAt: DateTime.utc(2026),
  environment: ExchangeEnvironment.testnet,
);

/// A pay order whose two legs are fiat: nothing to draw on a chain.
Order fiatOnlyPayOrder() => Order.fiatPayment(
  orderId: 'pay',
  orderType: OrderType.fiatPayment,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 3,
  payinAmount: 100,
  payinCurrency: 'CRC',
  payoutAmount: 100,
  payoutCurrency: 'CRC',
  payinMethod: OrderPaymentMethod.sinpe,
  payoutMethod: OrderPaymentMethod.sinpe,
  orderStatus: OrderStatus.inProgress,
  payinStatus: OrderPayinStatus.completed,
  payoutStatus: OrderPayoutStatus.inProgress,
  createdAt: DateTime.utc(2026),
  environment: ExchangeEnvironment.testnet,
);
