import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow_bloc.dart';
import 'package:bull_exchange/src/exchange_payout_wallets.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sync/sync.dart' show WalletLifecycleCapability;

import '../buy_fixtures.dart';

class _Orders extends Mock implements ExchangeOrders {}

class _Inventory extends Mock implements WalletInventory {}

class _Native extends Mock implements WalletLifecycleCapability {}

class _PayjoinSessions extends Mock implements PayjoinSessions {}

class _PayjoinReceiver extends Mock implements PayjoinReceiver {}

class _PayjoinPolicy extends Mock implements PayjoinPolicyAccess {}

Matcher _amountOf<T extends OrderAmount>(double amount) =>
    isA<T>().having((a) => a.amount, 'amount', amount);

void main() {
  late _Orders orders;

  setUpAll(() {
    registerFallbackValue(const FiatAmount(1));
    registerFallbackValue(FiatCurrency.cad);
    registerFallbackValue(BtcNetwork.bitcoin);
  });
  setUp(() {
    orders = _Orders();
    when(
      () => orders.placeBuyOrder(
        toAddress: any(named: 'toAddress'),
        orderAmount: any(named: 'orderAmount'),
        currency: any(named: 'currency'),
        network: any(named: 'network'),
        isOwner: any(named: 'isOwner'),
        ownerFullName: any(named: 'ownerFullName'),
        toInvoice: any(named: 'toInvoice'),
      ),
    ).thenAnswer((_) async => WriteDone(buyOrder()));
  });

  Future<ExchangeWrite<BuyOrder>> create(
    Destination destination, [
    BuyPayoutOwner owner = const BuyPayoutOwner(),
  ]) async {
    final exchange = exchangeForTesting(
      orders: (_) => orders,
      access: fixedAccessForTesting(const ExchangeAccessSignedIn(buySession)),
    );
    final calls = buyFlowCallsOf(exchange, buySession, (
      payouts: ExchangePayoutWallets(_Inventory(), _Native()),
      payjoinSessions: _PayjoinSessions(),
      payjoinReceiver: _PayjoinReceiver(),
      payjoinPolicy: _PayjoinPolicy(),
      pollWallet: (_) async {},
      labelOrders: (_) async {},
      validateDestination: (_, {required isTestnet}) async =>
          const Err(BuyAddressInvalid()),
    ));
    final ordering =
        applyBuy(buyExternalEntry(destination), [
              const BuyAmountChanged(AmountTyped('10')),
              BuyOwnerChanged(owner),
              const BuyContinuePressed(),
            ]).state
            as BuyOrdering;
    final answer = await calls.create(OrderSendCreate(ordering.request, 1));
    return (answer.answer as GateAdmitted<ExchangeWrite<BuyOrder>>).result;
  }

  const lightning = DestinationAddress(
    BtcNetwork.lightning,
    'alan@example.com',
  );

  void lightningAnswers(Result<bool, ExchangeFailure> answer) => when(
    () =>
        orders.canReceiveAtLightningAddress('alan@example.com', orderId: 'b-1'),
  ).thenAnswer((_) async => answer);

  test(
    'a Lightning address is checked for the order it was made for',
    () async {
      lightningAnswers(const Ok(true));
      expect(await create(lightning), isA<WriteDone<BuyOrder>>());

      lightningAnswers(const Ok(false));
      expect(
        await create(lightning),
        isA<WriteRefused<BuyOrder>>().having(
          (write) => write.reason.lightningAddressRefused,
          'lightningAddressRefused',
          isTrue,
        ),
      );
    },
  );

  test('a check that cannot run does not stop the purchase', () async {
    lightningAnswers(const Err(ExchangeOrderLoadFailure()));
    expect(await create(lightning), isA<WriteDone<BuyOrder>>());
  });

  test('the order says whose address it pays', () async {
    await create(
      const DestinationAddress(BtcNetwork.liquid, 'lq1other'),
      const BuyPayoutOwner(isUser: false, name: 'Alan Turing'),
    );
    verify(
      () => orders.placeBuyOrder(
        toAddress: 'lq1other',
        orderAmount: any(named: 'orderAmount', that: _amountOf<FiatAmount>(10)),
        currency: FiatCurrency.cad,
        network: BtcNetwork.liquid,
        isOwner: false,
        ownerFullName: 'Alan Turing',
      ),
    ).called(1);
  });

  test('an invoice is ordered as an invoice for its own amount', () async {
    await create(const DestinationInvoice('lnbc1invoice', amountSat: 20000));
    verify(
      () => orders.placeBuyOrder(
        toAddress: 'lnbc1invoice',
        toInvoice: true,
        orderAmount: any(
          named: 'orderAmount',
          that: _amountOf<BitcoinAmount>(0.0002),
        ),
        currency: FiatCurrency.cad,
        network: BtcNetwork.lightning,
        isOwner: true,
      ),
    ).called(1);
  });
}
