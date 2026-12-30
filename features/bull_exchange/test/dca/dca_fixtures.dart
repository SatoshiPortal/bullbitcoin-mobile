import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayoutWallet;
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';

import '../buy/buy_fixtures.dart';

export '../buy/buy_fixtures.dart'
    show buyOtherSession, buySession, buySummaryWith;

const dcaBitcoinWallet = BuyPayoutWallet(
  walletId: 'w-btc',
  rail: BtcNetwork.bitcoin,
  isDefault: true,
);
const dcaLiquidWallet = BuyPayoutWallet(
  walletId: 'w-lq',
  rail: BtcNetwork.liquid,
  isDefault: true,
);

DcaContext dcaContextWith({
  UserSummary? summary,
  List<BuyPayoutWallet> wallets = const [dcaBitcoinWallet, dcaLiquidWallet],
}) => DcaContext(summary: summary ?? buySummaryWith(), wallets: wallets);

final dcaContext = dcaContextWith();

const dcaPayout = DcaPayout(
  BtcNetwork.bitcoin,
  'bc1qdefault',
  wallet: dcaBitcoinWallet,
);

DcaFlowNext applyDca(DcaFlowState state, List<DcaFlowEvent> events) {
  var next = DcaFlowNext.stay(state);
  for (final event in events) {
    next = transitionDcaFlow(next.state, event);
  }
  return next;
}

final dcaLoadingState = dcaFlowStart(buySession).state;
final dcaSetupState = applyDca(dcaLoadingState, [
  DcaContextLoaded(1, ReadGot(dcaContext)),
  const DcaAmountChanged(
    AmountRateArrived(ExchangeCatalog.cad, ReadGot(50000.0)),
  ),
]).state;
final dcaPayoutState = applyDca(dcaSetupState, const [
  DcaAmountChanged(AmountTyped('10')),
  DcaFrequencyPicked(DcaBuyFrequency.weekly),
  DcaContinuePressed(),
]).state;
final dcaReviewState = applyDca(dcaPayoutState, const [
  DcaWalletChosen(dcaBitcoinWallet),
  DcaWalletAddressRead(dcaBitcoinWallet, 'bc1qdefault'),
]).state;
final dcaConfirmingState = applyDca(dcaReviewState, const [
  DcaConfirmPressed(),
]).state;
final dcaPlan = (dcaReviewState as DcaReview).plan;
final dcaDoneState = applyDca(dcaConfirmingState, [
  DcaConfirmChanged(ConfirmAnswered(1, GateAdmitted(WriteDone(dcaPlan)))),
]).state;
