import 'package:swaps/order_swaps.dart';
import 'package:exchange/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:preferences/preferences.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart' as bb;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _MockSettingsRepository extends Mock implements Preferences {}

class _MockWalletTransactionRepository extends Mock
    implements WalletTransactionRepository {}

class _MockSwapStore extends Mock implements SwapStore {}

class _MockPayjoinSessions extends Mock implements PayjoinSessions {}

class _MockExchangeOrders extends Mock implements ExchangeOrders {}

class _MockGetTransactionOrderSwapsUsecase extends Mock
    implements GetTransactionOrderSwapsUsecase {}

const _txId = 'tx-1';

/// Unwraps a successful Result; a failure here is a test-setup mistake.
List<Transaction> unwrap(bb.Result<List<Transaction>, TransactionFailure> r) =>
    switch (r) {
      bb.Ok(:final value) => value,
      bb.Err(:final failure) => fail('expected transactions, got $failure'),
    };

void main() {
  late _MockSettingsRepository settingsRepository;
  late _MockWalletTransactionRepository walletTransactionRepository;
  late _MockSwapStore swapStore;
  late _MockPayjoinSessions payjoinSessions;
  late _MockExchangeOrders mainnetOrderRepository;
  late _MockExchangeOrders testnetOrderRepository;
  late List<ExchangeEnvironment> exchangeOrdersRequests;
  late _MockGetTransactionOrderSwapsUsecase getTransactionOrderSwapsUsecase;
  late GetTransactionsByTxIdUsecase usecase;

  setUp(() {
    settingsRepository = _MockSettingsRepository();
    walletTransactionRepository = _MockWalletTransactionRepository();
    swapStore = _MockSwapStore();
    payjoinSessions = _MockPayjoinSessions();
    mainnetOrderRepository = _MockExchangeOrders();
    testnetOrderRepository = _MockExchangeOrders();
    exchangeOrdersRequests = [];
    getTransactionOrderSwapsUsecase = _MockGetTransactionOrderSwapsUsecase();
    usecase = GetTransactionsByTxIdUsecase(
      settingsRepository: settingsRepository,
      walletTransactionRepository: walletTransactionRepository,
      swapStore: swapStore,
      payjoinSessions: payjoinSessions,
      exchange: exchangeForTesting(
        orders: (environment) {
          exchangeOrdersRequests.add(environment);
          return environment == ExchangeEnvironment.testnet
              ? testnetOrderRepository
              : mainnetOrderRepository;
        },
      ),
      getTransactionOrderSwapsUsecase: getTransactionOrderSwapsUsecase,
    );

    when(() => settingsRepository.fetch())
        .thenAnswer((_) async => Ok(_settings()));
    when(
      () => walletTransactionRepository.getWalletTransactions(
        txId: any(named: 'txId'),
        environment: any(named: 'environment'),
      ),
    ).thenAnswer((_) async => Ok([]));
    when(() => swapStore.byTxId(any())).thenAnswer((_) async => const Ok(null));
    when(() => getTransactionOrderSwapsUsecase.execute()).thenAnswer(
      (_) async => const bb.Ok<List<OrderSwapRecord>, TransactionFailure>([]),
    );
  });

  test(
    'regtest tx lookup keeps the indexed swap lockup without querying Exchange',
    () async {
      NetworkCapabilities.regtestExchange = false;
      addTearDown(() => NetworkCapabilities.regtestExchange = null);
      when(settingsRepository.fetch).thenAnswer(
        (_) async => Ok(
          const SettingsEntity(
            environment: Environment.regtest,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
          ),
        ),
      );
      const walletTx = WalletTransaction(
        walletId: 'bitcoin-wallet',
        network: BitcoinNetwork.regtest,
        direction: WalletTransactionDirection.outgoing,
        status: WalletTransactionStatus.pending,
        txId: _txId,
        amountSat: 50000,
        feeSat: 1,
        vsize: 100,
        inputs: [],
        outputs: [],
        isRbf: false,
      );
      final swap = Swap.chain(
        id: 'chain-swap',
        keyIndex: 0,
        type: SwapType.bitcoinToLiquid,
        status: SwapStatus.paid,
        network: BitcoinNetwork.regtest,
        creationTime: DateTime.utc(2026),
        sendWalletId: walletTx.walletId,
        paymentAddress: 'bcrt1qlockup',
        paymentAmount: walletTx.amountSat,
        sendTxid: walletTx.txId,
        receiveWalletId: 'liquid-wallet',
      );
      when(
        () => walletTransactionRepository.getWalletTransactions(
          txId: _txId,
          environment: Environment.regtest,
        ),
      ).thenAnswer((_) async => Ok([walletTx]));
      when(() => swapStore.byTxId(_txId)).thenAnswer((_) async => Ok(swap));
      when(() => payjoinSessions.byTransactionId(_txId))
          .thenAnswer((_) async => const Ok([]));

      final transaction = unwrap(await usecase.execute(_txId)).single;

      expect(transaction.walletTransaction, walletTx);
      expect(transaction.swap, same(swap));
      expect(transaction.order, isNull);
      expect(transaction.orderSwap, isNull);
      verify(
        () => walletTransactionRepository.getWalletTransactions(
          txId: _txId,
          environment: Environment.regtest,
        ),
      ).called(1);
      expect(exchangeOrdersRequests, isEmpty);
      verifyZeroInteractions(mainnetOrderRepository);
      verifyZeroInteractions(testnetOrderRepository);
      verify(() => payjoinSessions.byTransactionId(_txId)).called(1);
      verify(() => swapStore.byTxId(_txId)).called(1);
      verifyZeroInteractions(getTransactionOrderSwapsUsecase);
    },
  );

  test(
    'mainnet tx lookup joins an order swap to its wallet transaction',
    () async {
      const walletTx = WalletTransaction(
        walletId: 'bitcoin-wallet',
        network: BitcoinNetwork.mainnet,
        direction: WalletTransactionDirection.outgoing,
        status: WalletTransactionStatus.pending,
        txId: _txId,
        amountSat: 50000,
        feeSat: 1,
        vsize: 100,
        inputs: [],
        outputs: [],
        isRbf: false,
      );
      final orderSwap = _sendOrderSwap(walletTx);
      when(
        () => walletTransactionRepository.getWalletTransactions(
          txId: _txId,
          environment: Environment.mainnet,
        ),
      ).thenAnswer((_) async => Ok([walletTx]));
      when(() => payjoinSessions.byTransactionId(_txId))
          .thenAnswer((_) async => const Ok([]));
      when(() => mainnetOrderRepository.getOrderByTxId(_txId))
          .thenAnswer((_) async => const Ok(null));
      when(() => getTransactionOrderSwapsUsecase.execute())
          .thenAnswer((_) async => Ok([orderSwap]));

      final transaction = unwrap(await usecase.execute(_txId)).single;

      expect(transaction.walletTransaction, walletTx);
      expect(transaction.orderSwap, same(orderSwap));
      verify(() => getTransactionOrderSwapsUsecase.execute()).called(1);
    },
  );

  test(
    'credential failure does not hide the remaining transaction data',
    () async {
      final payjoin = _payjoinSession();
      when(() => payjoinSessions.byTransactionId(_txId))
          .thenAnswer((_) async => Ok([payjoin]));
      when(() => mainnetOrderRepository.getOrderByTxId(_txId))
          .thenAnswer((_) async => const Err(ExchangeCredentialReadFailure()));
      final transactions = unwrap(await usecase.execute(_txId));
      expect(transactions, hasLength(1));
      expect(transactions.single.payjoin, payjoin);
      expect(transactions.single.order, isNull);
    },
  );

  test(
    'keeps the order when only a payjoin session is found for the txid',
    () async {
      final payjoin = _payjoinSession();
      final order = _buyOrder();
      when(() => payjoinSessions.byTransactionId(_txId))
          .thenAnswer((_) async => Ok([payjoin]));
      when(() => mainnetOrderRepository.getOrderByTxId(_txId))
          .thenAnswer((_) async => Ok(order));

      final transactions = unwrap(await usecase.execute(_txId));

      expect(transactions, hasLength(1));
      expect(transactions.single.payjoin, payjoin);
      // Without this the order-anchored details screen renders as a payjoin
      // session until the wallet indexes the broadcast.
      expect(transactions.single.order, order);
    },
  );

  test('still returns the payjoin when no order matches the txid', () async {
    final payjoin = _payjoinSession();
    when(() => payjoinSessions.byTransactionId(_txId))
        .thenAnswer((_) async => Ok([payjoin]));
    when(() => mainnetOrderRepository.getOrderByTxId(_txId))
        .thenAnswer((_) async => const Ok(null));

    final transactions = unwrap(await usecase.execute(_txId));

    expect(transactions, hasLength(1));
    expect(transactions.single.payjoin, payjoin);
    expect(transactions.single.order, isNull);
  });
}

SettingsEntity _settings() => const SettingsEntity(
  environment: Environment.mainnet,
  bitcoinUnit: BitcoinUnit.btc,
  currencyCode: 'CAD',
);

OrderSwapRecord _sendOrderSwap(WalletTransaction walletTx) => OrderSwapRecord(
  localId: 'send-order',
  purpose: OrderSwapPurpose.sendLightning,
  network: BitcoinNetwork.mainnet,
  inNetwork: OrderSwapNetwork.bitcoin,
  outNetwork: OrderSwapNetwork.lightning,
  isInAmountFixed: true,
  requestedAmountSat: BigInt.from(walletTx.amountSat),
  sourceWalletId: walletTx.walletId,
  destination: 'lightning-invoice',
  fallback: 'bitcoin-address',
  localPayinTransactionId: walletTx.txId,
  order: OrderSwap(
    orderId: 'send-server-order',
    orderNumber: 1,
    inNetwork: OrderSwapNetwork.bitcoin,
    outNetwork: OrderSwapNetwork.lightning,
    payinAmountSat: BigInt.from(walletTx.amountSat),
    payoutAmountSat: BigInt.from(49900),
    payinCurrency: 'BTC',
    payoutCurrency: 'BTC',
    payinMethod: 'bitcoin',
    payoutMethod: 'lightning',
    orderType: 'Swap',
    orderStatus: 'In Progress',
    payinStatus: 'Pending',
    payoutStatus: 'Pending',
    messageCode: '',
    createdAt: DateTime.utc(2026),
    confirmationDeadline: DateTime.utc(2026, 1, 1, 0, 5),
  ),
  createdAt: DateTime.utc(2026),
  localStatus: OrderSwapLocalStatus.payinBroadcast,
);

PayjoinSession _payjoinSession() => PayjoinReceiverSession(
  status: PayjoinStatus.completed,
  id: 'payjoin-1',
  network: BitcoinNetwork.mainnet,
  walletId: 'wallet-1',
  createdAt: DateTime.utc(2026, 8, 19),
  expiresAt: DateTime.utc(2026, 8, 20),
  payjoinUri: 'bitcoin:address?pj=https://payjoin.example',
  transactionId: _txId,
);

Order _buyOrder() => Order.buy(
  orderId: 'order-1',
  orderType: OrderType.buy,
  message: OrderMessage(code: '', message: ''),
  orderNumber: 1,
  payinAmount: 100,
  payinCurrency: 'CAD',
  payoutAmount: 0.001,
  payoutCurrency: 'BTC',
  payinMethod: OrderPaymentMethod.eTransfer,
  payoutMethod: OrderPaymentMethod.bitcoin,
  orderStatus: OrderStatus.inProgress,
  payinStatus: OrderPayinStatus.completed,
  payoutStatus: OrderPayoutStatus.completed,
  createdAt: DateTime.utc(2026, 8, 19),
  payjoinDetails: OrderPayjoinDetails(txid: _txId),
  environment: ExchangeEnvironment.mainnet,
);
