import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';

class _Read extends Mock implements GetTransactionsUsecase {}

class _Labels extends Mock implements RefreshTransactionLabelsUsecase {}

Transaction _walletTx({
  required String id,
  required WalletTransactionDirection direction,
  required DateTime timestamp,
}) => Transaction(
  walletTransaction: WalletTransaction(
    walletId: 'wallet-1',
    network: BitcoinNetwork.mainnet,
    direction: direction,
    status: WalletTransactionStatus.confirmed,
    txId: id,
    amountSat: 10000,
    feeSat: 100,
    vsize: 141,
    inputs: const [],
    outputs: const [],
    confirmationTime: timestamp,
    isRbf: false,
  ),
);

Transaction _buyOrder({required String id, required DateTime timestamp}) =>
    Transaction(
      order: Order.buy(
        orderId: id,
        orderType: OrderType.buy,
        message: OrderMessage(code: '', message: ''),
        orderNumber: 1,
        payinAmount: 100,
        payinCurrency: 'CAD',
        payoutAmount: 0.001,
        payoutCurrency: 'BTC',
        payinMethod: OrderPaymentMethod.cadBalance,
        payoutMethod: OrderPaymentMethod.bitcoin,
        orderStatus: OrderStatus.completed,
        payinStatus: OrderPayinStatus.completed,
        payoutStatus: OrderPayoutStatus.completed,
        createdAt: timestamp,
        environment: ExchangeEnvironment.mainnet,
      ),
    );

Transaction _sellOrder({required String id, required DateTime timestamp}) =>
    Transaction(
      order: Order.sell(
        orderId: id,
        orderType: OrderType.sell,
        message: OrderMessage(code: '', message: ''),
        orderNumber: 2,
        payinAmount: 0.001,
        payinCurrency: 'BTC',
        payoutAmount: 100,
        payoutCurrency: 'CAD',
        payinMethod: OrderPaymentMethod.bitcoin,
        payoutMethod: OrderPaymentMethod.cadBalance,
        orderStatus: OrderStatus.completed,
        payinStatus: OrderPayinStatus.completed,
        payoutStatus: OrderPayoutStatus.completed,
        createdAt: timestamp,
        environment: ExchangeEnvironment.mainnet,
      ),
    );

Transaction _lnSendSwap({required String id, required DateTime timestamp}) =>
    Transaction(
      swap: Swap.lnSend(
        id: id,
        keyIndex: 0,
        type: SwapType.bitcoinToLightning,
        status: SwapStatus.completed,
        network: BitcoinNetwork.mainnet,
        creationTime: timestamp,
        sendWalletId: 'wallet-1',
        invoice: 'lnbc1test',
        paymentAddress: 'bc1qtest',
        paymentAmount: 5000,
        sendTxid: 'lockup-$id',
      ),
    );

List<Transaction> _rows(TransactionsState state) =>
    state.filteredTransactionsByDay?.values.expand((items) => items).toList() ??
    const [];

void main() {
  group('TransactionsState multi-select filters', () {
    final day1 = DateTime.utc(2026, 6, 1, 10);
    final day2 = DateTime.utc(2026, 6, 2, 12);
    final day3 = DateTime.utc(2026, 6, 3, 14);

    final sendTx = _walletTx(
      id: 'send-1',
      direction: WalletTransactionDirection.outgoing,
      timestamp: day3,
    );
    final receiveTx = _walletTx(
      id: 'recv-1',
      direction: WalletTransactionDirection.incoming,
      timestamp: day2,
    );
    final buyTx = _buyOrder(id: 'buy-1', timestamp: day1);
    final sellTx = _sellOrder(id: 'sell-1', timestamp: day2);
    final lnSend = _lnSendSwap(id: 'ln-send-1', timestamp: day1);

    test('empty filters and {all} both behave as All', () {
      final defaultState = TransactionsState(
        transactions: [sendTx, receiveTx, buyTx],
      );
      expect(defaultState.filters, isEmpty);
      expect(defaultState.isAll, isTrue);
      expect(defaultState.isFilterActive, isFalse);
      expect(_rows(defaultState), [sendTx, receiveTx, buyTx]);

      final explicitAll = defaultState.copyWith(
        filters: const {TransactionsFilter.all},
      );
      expect(explicitAll.isAll, isTrue);
      expect(explicitAll.isFilterActive, isFalse);
      expect(_rows(explicitAll), [sendTx, receiveTx, buyTx]);
    });

    test('returns union across wallet and exchange filters in day order', () {
      final state = TransactionsState(
        transactions: [buyTx, receiveTx, sendTx, sellTx],
        filters: const {TransactionsFilter.send, TransactionsFilter.buy},
      );

      expect(state.isAll, isFalse);
      expect(state.isFilterActive, isTrue);
      expect(_rows(state), [sendTx, buyTx]);
    });

    test('deduplicates a transaction matching multiple active filters', () {
      final state = TransactionsState(
        transactions: [lnSend, receiveTx],
        filters: const {TransactionsFilter.send, TransactionsFilter.swap},
      );

      expect(_rows(state), [lnSend]);
    });

    test('hasActivity remains true when active filters match no rows', () {
      final state = TransactionsState(
        transactions: [receiveTx],
        filters: const {TransactionsFilter.buy, TransactionsFilter.sell},
      );

      expect(state.filteredTransactionsByDay, isEmpty);
      expect(state.hasActivity, isTrue);
    });
  });

  group('TransactionsCubit multi-select filters', () {
    late TransactionsCubit cubit;

    setUp(() {
      cubit = TransactionsCubit(
        getTransactionsUsecase: _Read(),
        refreshTransactionLabelsUsecase: _Labels(),
        watchStartedWalletSyncsUsecase: const Stream.empty(),
        watchFinishedWalletSyncsUsecase: const Stream.empty(),
      );
    });

    tearDown(() => cubit.close());

    test('toggleFilter adds, combines, removes, and returns to All', () {
      cubit.toggleFilter(TransactionsFilter.send);
      expect(cubit.state.filters, const {TransactionsFilter.send});

      cubit.toggleFilter(TransactionsFilter.buy);
      expect(cubit.state.filters, const {
        TransactionsFilter.send,
        TransactionsFilter.buy,
      });

      cubit.toggleFilter(TransactionsFilter.send);
      expect(cubit.state.filters, const {TransactionsFilter.buy});

      cubit.toggleFilter(TransactionsFilter.buy);
      expect(cubit.state.filters, isEmpty);
      expect(cubit.state.isAll, isTrue);
    });

    test('toggleFilter(all) and resetFilters clear active filters', () {
      cubit.setFilters(const {
        TransactionsFilter.receive,
        TransactionsFilter.sell,
      });
      expect(cubit.state.isFilterActive, isTrue);

      cubit.toggleFilter(TransactionsFilter.all);
      expect(cubit.state.filters, isEmpty);

      cubit.setFilters(const {TransactionsFilter.payjoin});
      cubit.resetFilters();
      expect(cubit.state.filters, isEmpty);
    });

    test(
      'exchange-only rejects wallet filters without emitting or clearing',
      () async {
        final exchange = TransactionsCubit(
          exchangeOnly: true,
          getTransactionsUsecase: _Read(),
          refreshTransactionLabelsUsecase: _Labels(),
          watchStartedWalletSyncsUsecase: const Stream.empty(),
          watchFinishedWalletSyncsUsecase: const Stream.empty(),
        );
        addTearDown(exchange.close);

        final changes = <Set<TransactionsFilter>>[];
        exchange.stream.listen((state) => changes.add(state.filters));

        exchange.setFilters(const {TransactionsFilter.receive});
        exchange.setFilters(const {TransactionsFilter.buy});
        exchange.setFilters(const {TransactionsFilter.buy});
        exchange.setFilters(const {
          TransactionsFilter.buy,
          TransactionsFilter.sell,
        });
        exchange.setFilters(const {TransactionsFilter.send});
        exchange.toggleFilter(TransactionsFilter.send);
        exchange.resetFilters();
        await pumpEventQueue();

        expect(changes, const [
          {TransactionsFilter.buy},
          {TransactionsFilter.buy, TransactionsFilter.sell},
          <TransactionsFilter>{},
        ]);
      },
    );
  });
}
