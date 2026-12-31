import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:fees/fees.dart';
import 'package:bull_exchange/src/payin/app_wallet_funds.dart';
import 'package:bull_exchange/src/payin/app_wallet.dart';
import 'package:bull_exchange/src/payin/payin_funds.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';

import '../recipients/recipient_fixture.dart';

const sellSession = ExchangeSession(
  environment: ExchangeEnvironment.mainnet,
  epoch: 1,
  sessionId: 'a',
);
const sellOtherSession = ExchangeSession(
  environment: ExchangeEnvironment.mainnet,
  epoch: 2,
  sessionId: 'b',
);

final sellNow = DateTime.utc(2026, 11, 24, 11);

final sellSummary = UserSummary(
  userNumber: 7,
  groups: const ['KYC_IDENTITY_VERIFIED'],
  profile: const UserProfile(firstName: 'Ada', lastName: 'Lovelace'),
  email: 'ada@example.com',
  balances: const [UserBalance(amount: 0, currencyCode: 'CAD')],
  currency: 'CAD',
  dca: const UserDca(isActive: false),
  autoBuy: const UserAutoBuy(
    isActive: false,
    addresses: UserAutoBuyAddresses(),
  ),
);

const sellWallet = AppWallet(walletId: 'w-1', rail: BtcNetwork.bitcoin);

final sellContext = SellContext(sellSummary, wallets: const [sellWallet]);

/// The fixture's one wallet, preselected when the amount step opens.
const sellAppWallet = PayinFromAppWallet('w-1', BtcNetwork.bitcoin);

SellOrder sellOrder({
  OrderPayinStatus payinStatus = OrderPayinStatus.awaitingPayment,
  String? bip21URI,
  double payinAmount = 0.0002,
}) => Order.sell(
  orderId: 's-1',
  orderType: OrderType.sell,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 1,
  payinAmount: payinAmount,
  payinCurrency: 'BTC',
  payoutAmount: 10,
  payoutCurrency: 'CAD',
  payinMethod: OrderPaymentMethod.bitcoin,
  payoutMethod: OrderPaymentMethod.cadBalance,
  orderStatus: OrderStatus.inProgress,
  payinStatus: payinStatus,
  payoutStatus: OrderPayoutStatus.notStarted,
  confirmationDeadline: DateTime.utc(2026, 11, 24, 12),
  createdAt: DateTime.utc(2026, 11, 24, 10),
  bitcoinAddress: 'bc1qdeposit',
  bip21URI: bip21URI,
  isTestnet: false,
) as SellOrder;

final sellBankRecipient = recipientFixture(
  'r-bank',
  RecipientType.bankTransferCad,
  isOwner: true,
).recipient;
final sellInteracRecipient = recipientFixture(
  'r-interac',
  RecipientType.interacEmailCad,
  isOwner: true,
  securityQuestion: 'Pet name?',
  securityAnswer: 'Rex',
).recipient;
final sellThirdPartyRecipient = recipientFixture(
  'r-third',
  RecipientType.bankTransferCad,
  isOwner: false,
).recipient;

SellFlowState applySell(SellFlowState state, List<SellFlowEvent> events) {
  var current = state;
  for (final event in events) {
    current = transitionSellFlow(current, event).state;
  }
  return current;
}

final sellLoadingState = sellFlowStart(sellSession).state;
final sellAmountState = _amountStateFor(sellContext);

/// The amount step of an account that holds 950 CAD.
final sellFundedAmountState = _amountStateFor(
  SellContext(
    sellSummary.copyWith(
      balances: const [UserBalance(amount: 950, currencyCode: 'CAD')],
    ),
    wallets: const [sellWallet],
  ),
);

SellFlowState _amountStateFor(SellContext context) =>
    applySell(sellLoadingState, [
      SellContextLoaded(1, ReadGot(context)),
      const SellAmountChanged(
        AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
      ),
    ]);

/// Continue on 10 CAD from the app wallet: its funds are being read.
final sellCheckingFundsState = applySell(sellAmountState, const [
  SellAmountChanged(AmountTyped('10')),
  SellAmountChanged(AmountContinuePressed()),
]);

/// The amount [sellCheckingFundsState] checks the wallet's funds for.
EnteredAmount get sellCheckedAmount => switch (sellCheckingFundsState) {
  SellAmount(funds: PayinFundsChecking(:final amount)) => amount,
  _ => throw StateError('not checking funds'),
};

final sellPayoutState = applySell(sellCheckingFundsState, [
  SellFundsRead(
    sellAppWallet,
    sellCheckedAmount,
    const AppWalletBalance(balanceSats: 150000, maxSats: 140000),
  ),
]);
final sellRecipientState = applySell(sellPayoutState, const [
  SellPayoutPicked(SellPayoutChoice.recipient),
]);
final sellRequirementsState = applySell(sellRecipientState, [
  SellRecipientPicked(sellInteracRecipient),
]);
final sellOrderingFromRecipient = applySell(sellRecipientState, [
  SellRecipientPicked(sellBankRecipient),
]);
final sellOrderingState = applySell(sellPayoutState, const [
  SellPayoutPicked(SellPayoutChoice.balance),
]);
const sellFees = FeeOptions(
  fastest: RelativeFee(2500),
  economic: RelativeFee(1250),
  slow: RelativeFee(500),
  minRelay: RelativeFee(25),
);

/// The review's payin options once the fee estimates are in: fastest, RBF
/// on, the wallet picks the coins, payjoin on.
const sellDefaultOptions = PayinSpendOptions(
  fee: PayinFeeRate(2500),
  replaceByFee: true,
  coins: {},
  payjoin: true,
);

final sellReviewState = applySell(sellOrderingState, [
  SellOrderChanged(
    OrderCreateAnswered(1, GateAdmitted(WriteDone<Order>(sellOrder()))),
  ),
  const SellSpendChanged(SpendFeesLoaded(1, sellFees)),
]);
final sellPayingState = applySell(sellReviewState, [
  SellConfirmPressed(sellNow),
]);
final sellDoneState = SellDone(
  (sellReviewState as SellOrdering).open,
  sellOrder(payinStatus: OrderPayinStatus.inProgress),
  'tx-1',
);
