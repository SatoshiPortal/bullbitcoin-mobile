import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';

import 'animation_fixtures.dart';

class _Wallets extends Mock implements GetTransactionWalletUsecase {}

class _ByTxId extends Mock implements GetTransactionsByTxIdUsecase {}

class _WalletTx extends Mock implements GetWalletTransactionUsecase {}

class _OrderSwap extends Mock implements GetTransactionOrderSwapUsecase {}

class _WatchTx extends Mock implements WatchWalletTransactionByTxIdUsecase {}

class _Swap extends Mock implements GetTransactionSwapUsecase {}

class _Payjoin extends Mock implements GetPayjoinByIdUsecase {}

class _PayjoinByTx extends Mock implements GetPayjoinByTxIdUsecase {}

class _Order extends Mock implements GetTransactionOrderUsecase {}

class _WatchSwap extends Mock implements WatchTransactionSwapUsecase {}

class _WatchPayjoin extends Mock implements WatchPayjoinUsecase {}

class _WatchOrderSwap extends Mock
    implements WatchTransactionOrderSwapUsecase {}

class _SaveNote extends Mock implements SaveTransactionNoteUsecase {}

class _DeleteNote extends Mock implements DeleteTransactionNoteUsecase {}

class _Suggestions extends Mock
    implements GetTransactionNoteSuggestionsUsecase {}

class _Broadcast extends Mock implements BroadcastOriginalTransactionUsecase {}

class _RetryPayjoin extends Mock implements RetryPayjoinProposalUsecase {}

class _RetrySwap extends Mock implements RetrySwapUsecase {}

void main() {
  late _Wallets wallets;
  late _WalletTx walletTxs;
  late _Swap swaps;
  late _WatchSwap swapEvents;
  late _Order orders;
  late _ByTxId byTxId;
  late _WatchTx watchTx;
  late ExchangeSession? exchangeSession;
  late TransactionDetailsCubit cubit;

  final sent = Transaction(walletTransaction: walletTx('tx'));
  final wallet = walletRegistrationForTesting(
    id: 'wallet',
    network: BitcoinNetwork.testnet,
  );

  setUp(() {
    wallets = _Wallets();
    walletTxs = _WalletTx();
    swaps = _Swap();
    swapEvents = _WatchSwap();
    orders = _Order();
    byTxId = _ByTxId();
    watchTx = _WatchTx();
    exchangeSession = const ExchangeSession(
      environment: ExchangeEnvironment.testnet,
      epoch: 1,
      sessionId: 'test-session',
    );
    cubit = TransactionDetailsCubit(
      getTransactionWalletUsecase: wallets,
      getTransactionsByTxIdUsecase: byTxId,
      getWalletTransactionUsecase: walletTxs,
      getTransactionOrderSwapUsecase: _OrderSwap(),
      watchWalletTransactionByTxIdUsecase: watchTx,
      getTransactionSwapUsecase: swaps,
      getPayjoinByIdUsecase: _Payjoin(),
      getPayjoinByTxIdUsecase: _PayjoinByTx(),
      getTransactionOrderUsecase: orders,
      watchTransactionSwapUsecase: swapEvents,
      watchPayjoinUsecase: _WatchPayjoin(),
      watchTransactionOrderSwapUsecase: _WatchOrderSwap(),
      saveTransactionNoteUsecase: _SaveNote(),
      deleteTransactionNoteUsecase: _DeleteNote(),
      getTransactionNoteSuggestionsUsecase: _Suggestions(),
      broadcastOriginalTransactionUsecase: _Broadcast(),
      retryPayjoinProposalUsecase: _RetryPayjoin(),
      retrySwapUsecase: _RetrySwap(),
      currentExchangeSession: () => exchangeSession,
    );
    addTearDown(cubit.close);
  });

  test(
    'a partial order stays visible while loading and retries after failure',
    () async {
      final seed = fiatOnlyPayOrder();
      final initial = Completer<Result<Order, TransactionFailure>>();
      final retry = Completer<Result<Order, TransactionFailure>>();
      var count = 0;
      when(() => orders.execute(seed.orderId))
          .thenAnswer((_) => count++ == 0 ? initial.future : retry.future);
      cubit.showTransaction(Transaction(order: seed));
      expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.loading);
      expect(cubit.state.transaction?.order, same(seed));
      initial.complete(const Err(TransactionOrderUnavailableFailure()));
      await pumpEventQueue();
      expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.failedOffline);
      expect(cubit.state.transaction?.order, same(seed));
      expect(cubit.state.loadFailure, isNull);

      final reload = cubit.retryOrderDetails();
      expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.loading);
      retry.complete(Ok(seed));
      await reload;
      expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);
      verify(() => orders.execute(seed.orderId)).called(2);
    },
  );

  group('order details failures', () {
    final seed = fiatOnlyPayOrder();

    for (final linked in [false, true]) {
      test(
        'session change clears a pending order seed (linked=$linked)',
        () async {
          final pending = Completer<Result<Order, TransactionFailure>>();
          when(() => orders.execute(seed.orderId))
              .thenAnswer((_) => pending.future);
          cubit.showTransaction(
            linked ? sent.copyWith(order: seed) : Transaction(order: seed),
          );
          expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.loading);

          exchangeSession = null;
          pending.complete(
            linked ? const Err(TransactionNotFoundFailure()) : Ok(seed),
          );
          await pumpEventQueue();

          expect(
            cubit.state.orderDetailsStatus,
            OrderDetailsStatus.notRequested,
          );
          expect(cubit.state.transaction, linked ? sent : null);
          expect(cubit.state.failure, isNull);
        },
      );
    }

    test(
      'a non-network failure during enrichment is not an offline state',
      () async {
        const failure = TransactionNotFoundFailure();
        when(() => orders.execute(seed.orderId))
            .thenAnswer((_) async => const Err(failure));

        cubit.showTransaction(Transaction(order: seed));
        await pumpEventQueue();

        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.notRequested);
        expect(cubit.state.transaction?.order, same(seed));
        expect(cubit.state.failure, same(failure));
      },
    );

    test(
      'a failed refresh is recorded without removing complete details',
      () async {
        const failure = TransactionNotFoundFailure();
        when(() => orders.execute(seed.orderId))
            .thenAnswer((_) async => Ok(seed));
        await cubit.initByOrderId(seed.orderId);
        when(() => orders.execute(seed.orderId))
            .thenAnswer((_) async => const Err(failure));

        await cubit.refresh();

        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);
        expect(cubit.state.transaction?.order, same(seed));
        expect(cubit.state.failure, same(failure));
      },
    );

    test('a live order does not suppress a failed details load', () async {
      const failure = TransactionNotFoundFailure();
      when(() => orders.execute(seed.orderId))
          .thenAnswer((_) async => const Err(failure));
      cubit.showOrder(seed);

      await cubit.initByOrderId(seed.orderId);

      expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.notRequested);
      expect(cubit.state.transaction?.order, same(seed));
      expect(cubit.state.failure, same(failure));
    });
  });

  group('showOrder', () {
    final seed = fiatOnlyPayOrder();
    final completed = seed.copyWith(orderStatus: OrderStatus.completed);

    test(
      'updates a complete order without replacing the wallet transaction',
      () async {
        when(() => orders.execute(seed.orderId))
            .thenAnswer((_) async => Ok(seed));
        cubit.showTransaction(sent.copyWith(order: seed));
        await pumpEventQueue();
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);

        cubit.showOrder(completed);

        expect(cubit.state.transaction, sent.copyWith(order: completed));
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);
        verify(() => orders.execute(seed.orderId)).called(1);
      },
    );

    test(
      'does not enter loading after an offline failure without a retry',
      () async {
        when(() => orders.execute(seed.orderId)).thenAnswer(
          (_) async => const Err(TransactionOrderUnavailableFailure()),
        );
        cubit.showTransaction(Transaction(order: seed));
        await pumpEventQueue();
        expect(
          cubit.state.orderDetailsStatus,
          OrderDetailsStatus.failedOffline,
        );

        cubit.showOrder(completed);

        expect(
          cubit.state.orderDetailsStatus,
          OrderDetailsStatus.failedOffline,
        );
        expect(cubit.state.transaction?.order, same(completed));
        verify(() => orders.execute(seed.orderId)).called(1);
      },
    );

    test(
      'a live order renders without entering the history loading state',
      () async {
        final pending = Completer<Result<Order, TransactionFailure>>();
        when(() => orders.execute(seed.orderId))
            .thenAnswer((_) => pending.future);

        cubit.showOrder(seed);
        final load = cubit.initByOrderId(seed.orderId);

        expect(cubit.state.transaction?.order, same(seed));
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.notRequested);
        pending.complete(Ok(seed));
        await load;
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);
        cubit.showOrder(completed);
        expect(cubit.state.transaction?.order, same(completed));
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);
      },
    );
  });

  for (final incoming in [true, false]) {
    test(
      'a refund needs an incoming credit in the source wallet ($incoming)',
      () async {
        final swap = Swap.lnSend(
          id: 'swap',
          keyIndex: 0,
          type: SwapType.bitcoinToLightning,
          status: SwapStatus.refunded,
          network: BitcoinNetwork.testnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'wallet',
          invoice: '',
          paymentAddress: 'lockup-address',
          paymentAmount: 100000,
          refundTxid: 'refund',
        );
        final refund = walletTx(
          'refund',
          incoming: incoming,
        ).copyWith(amountSat: 99240);
        when(() => swaps.execute('swap')).thenAnswer((_) async => Ok(swap));
        when(() => swapEvents.execute('swap')).thenAnswer(
          (_) => const Stream<Result<Swap, TransactionFailure>>.empty(),
        );
        when(() => wallets.execute('wallet'))
            .thenAnswer((_) async => Ok(wallet));
        when(() => walletTxs.execute(txId: 'refund', walletId: 'wallet'))
            .thenAnswer((_) async => Ok(refund));

        await cubit.initBySwapId('swap', walletId: 'wallet');

        expect(cubit.state.swapRefundTransaction, incoming ? refund : isNull);
        verify(() => walletTxs.execute(txId: 'refund', walletId: 'wallet'))
            .called(1);
      },
    );
  }

  group('showTransaction', () {
    test(
      'a wallet reload prefers a fresh order over the pinned order',
      () async {
        final seed = fiatOnlyPayOrder();
        final completed = seed.copyWith(orderStatus: OrderStatus.completed);
        when(() => orders.execute(seed.orderId))
            .thenAnswer((_) async => Ok(seed));
        when(() => wallets.execute('wallet'))
            .thenAnswer((_) async => Ok(wallet));
        when(() => watchTx.execute(txId: 'tx', walletId: 'wallet'))
            .thenAnswer((_) => const Stream<WalletTransaction>.empty());
        when(() => byTxId.execute('tx'))
            .thenAnswer((_) async => Ok([sent.copyWith(order: seed)]));
        cubit.showTransaction(sent.copyWith(order: seed), walletId: 'wallet');
        await pumpEventQueue();
        await cubit.initByWalletTxId('tx', walletId: 'wallet');
        expect(cubit.state.transaction?.order, same(seed));

        when(() => byTxId.execute('tx'))
            .thenAnswer((_) async => Ok([sent.copyWith(order: completed)]));
        await cubit.refresh();

        expect(cubit.state.transaction?.order, same(completed));
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.complete);

        when(() => byTxId.execute('tx')).thenAnswer((_) async => Ok([sent]));
        await cubit.refresh();
        expect(cubit.state.transaction?.order, same(completed));

        exchangeSession = const ExchangeSession(
          environment: ExchangeEnvironment.testnet,
          epoch: 2,
          sessionId: 'other-session',
        );
        await cubit.refresh();
        expect(cubit.state.transaction, sent);
        expect(cubit.state.orderDetailsStatus, OrderDetailsStatus.notRequested);
      },
    );

    test('shows the transaction at once, then its wallet', () async {
      when(() => wallets.execute('wallet')).thenAnswer((_) async => Ok(wallet));

      cubit.showTransaction(sent, walletId: 'wallet');

      // Before any read returns: nothing left to wait for on screen.
      expect(cubit.state.transaction, sent);
      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.wallet, isNull);
      await pumpEventQueue();
      expect(cubit.state.wallet, wallet);
      expect(cubit.state.transaction, sent);
    });

    test('a wallet that cannot be read leaves the transaction shown', () async {
      when(() => wallets.execute('wallet')).thenAnswer(
        (_) async => const Err(TransactionUnexpectedFailure('wallet read')),
      );

      cubit.showTransaction(sent, walletId: 'wallet');
      await pumpEventQueue();

      expect(cubit.state.transaction, sent);
      expect(cubit.state.wallet, isNull);
      expect(cubit.state.failure, isNull);
    });

    test('without a wallet id nothing is read', () async {
      cubit.showTransaction(sent);
      await pumpEventQueue();

      expect(cubit.state.transaction, sent);
      verifyNever(() => wallets.execute(any()));
    });

    test('a recovered swap waits for its load', () async {
      // Its received amount is on the counterpart leg, which only the load
      // resolves: shown early, the lockup would headline as what was received.
      final recovered = Transaction(
        walletTransaction: walletTx('lockup'),
        swap: Swap.chain(
          id: 'chain',
          keyIndex: 0,
          type: SwapType.bitcoinToLiquid,
          status: SwapStatus.completed,
          network: BitcoinNetwork.testnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'wallet',
          sendTxid: 'lockup',
          paymentAddress: 'address',
          paymentAmount: 1000,
          recovered: true,
        ),
      );

      cubit.showTransaction(recovered, walletId: 'wallet');
      await pumpEventQueue();

      expect(cubit.state.transaction, isNull);
      expect(cubit.state.isLoading, isTrue);
      verifyNever(() => wallets.execute(any()));
    });

    test('never replaces a transaction already on screen', () async {
      when(() => wallets.execute('wallet')).thenAnswer((_) async => Ok(wallet));
      cubit.showTransaction(sent, walletId: 'wallet');
      await pumpEventQueue();

      cubit.showTransaction(
        Transaction(walletTransaction: walletTx('other')),
        walletId: 'other',
      );
      await pumpEventQueue();

      expect(cubit.state.transaction, sent);
      expect(cubit.state.wallet, wallet);
      verifyNever(() => wallets.execute('other'));
    });
  });
}
