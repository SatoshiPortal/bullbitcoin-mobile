import 'dart:async';

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/testing.dart';

import 'animation_fixtures.dart';
import 'details_cubit_fixture.dart';

class _Wallets extends Mock implements GetTransactionWalletUsecase {}

class _ByTxId extends Mock implements GetTransactionsByTxIdUsecase {}

class _WalletTx extends Mock implements GetWalletTransactionUsecase {}

class _WatchTx extends Mock implements WatchWalletTransactionByTxIdUsecase {}

class _Swap extends Mock implements GetTransactionSwapUsecase {}

class _WatchSwap extends Mock implements WatchTransactionSwapUsecase {}

class _Order extends Mock implements GetTransactionOrderUsecase {}

class _RefreshOrder extends Mock implements RefreshTransactionOrderUsecase {}

class _CancelOrder extends Mock implements CancelTransactionOrderUsecase {}

class _ReceiverSessions extends Fake implements PayjoinSessions {
  final PayjoinReceiverSession session;
  final reads = <String>[];
  int watches = 0;
  int txLookups = 0;
  PayjoinFailure? readFailure;
  Future<Result<List<PayjoinSession>, PayjoinFailure>>? txLookup;

  _ReceiverSessions(this.session);

  @override
  Future<Result<PayjoinSession?, PayjoinFailure>> byId(String sessionId) async {
    reads.add(sessionId);
    if (readFailure case final failure?) return Err(failure);
    return Ok(sessionId == session.id ? session : null);
  }

  @override
  Future<Result<List<PayjoinSession>, PayjoinFailure>> byTransactionId(
    String transactionId,
  ) async {
    txLookups++;
    return await txLookup ?? const Ok([]);
  }

  @override
  Stream<Result<PayjoinSession, PayjoinFailure>> watch({
    Set<String>? sessionIds,
    BitcoinNetwork? network,
  }) {
    watches++;
    return const Stream.empty();
  }
}

void main() {
  late _Wallets wallets;
  late _WalletTx walletTxs;
  late _WatchTx walletEvents;
  late _ByTxId byTxId;
  late _Swap swaps;
  late _WatchSwap swapEvents;
  late _Order orders;
  late ExchangeSession? exchangeSession;
  late TransactionDetailsCubit cubit;

  final sent = Transaction(walletTransaction: walletTx('tx'));
  final wallet = walletRegistrationForTesting(
    id: 'wallet',
    network: BitcoinNetwork.testnet,
  );

  late _RefreshOrder refreshOrder;
  late _CancelOrder cancelOrder;

  TransactionDetailsCubit createCubit({PayjoinSessions? sessions}) =>
      detailsCubitFixture(
        wallets: wallets,
        byTxId: byTxId,
        walletTxs: walletTxs,
        walletEvents: walletEvents,
        swaps: swaps,
        swapEvents: swapEvents,
        orders: orders,
        refreshOrder: refreshOrder,
        cancelOrder: cancelOrder,
        exchangeSession: () => exchangeSession,
        sessions: sessions,
      );

  setUp(() {
    refreshOrder = _RefreshOrder();
    cancelOrder = _CancelOrder();
    wallets = _Wallets();
    walletTxs = _WalletTx();
    walletEvents = _WatchTx();
    byTxId = _ByTxId();
    swaps = _Swap();
    swapEvents = _WatchSwap();
    orders = _Order();
    exchangeSession = const ExchangeSession(
      environment: ExchangeEnvironment.testnet,
      epoch: 1,
      sessionId: 'test-session',
    );
    cubit = createCubit();
    addTearDown(cubit.close);
  });

  group('incoming Payjoin details', () {
    const txId = 'proposal';
    final session = receiverSession(PayjoinStatus.completed, txId: txId);
    final pending = walletTx(txId, incoming: true);
    final confirmed = walletTx(txId, incoming: true, confirmed: true);
    late _ReceiverSessions sessions;
    late StreamController<WalletTransaction> confirmations;
    late WalletTransaction current;

    setUp(() {
      sessions = _ReceiverSessions(session);
      confirmations = StreamController<WalletTransaction>.broadcast();
      addTearDown(confirmations.close);
      current = pending;
      when(() => wallets.execute('wallet')).thenAnswer((_) async => Ok(wallet));
      when(() => walletTxs.execute(txId: txId, walletId: 'wallet', sync: true))
          .thenAnswer((_) async => Ok(current));
      when(() => walletEvents.execute(txId: txId, walletId: 'wallet'))
          .thenAnswer((_) => confirmations.stream);
      when(() => byTxId.execute(txId)).thenAnswer(
        (_) async =>
            Ok([Transaction(walletTransaction: current, payjoin: session)]),
      );
    });

    test('the open handoff keeps its details at confirmation', () async {
      final details = createCubit(sessions: sessions);
      addTearDown(details.close);
      await details.initByPayjoinId(session.id);
      expect(details.state.walletTransaction, pending);

      current = confirmed;
      confirmations.add(confirmed);
      await pumpEventQueue();

      expect(details.state.loadFailure, isNull);
      expect(details.state.walletTransaction, confirmed);
    });
  });

  group('Payjoin details storage readiness', () {
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.started,
      id: 'receiver',
      network: BitcoinNetwork.testnet,
      walletId: 'wallet',
      createdAt: DateTime.utc(2026),
      expiresAt: DateTime.utc(2100),
      payjoinUri: 'bitcoin:tb1q?pj=https://payjo.in',
    );
    late _ReceiverSessions sessions;
    late Completer<void> ready;
    late TransactionDetailsCubit details;
    late int waits;

    setUp(() {
      sessions = _ReceiverSessions(session);
      ready = Completer<void>();
      waits = 0;
      when(() => wallets.execute('wallet')).thenAnswer((_) async => Ok(wallet));
      details = detailsCubitFixture(
        wallets: wallets,
        sessions: sessions,
        untilReopened: () {
          waits++;
          return ready.future;
        },
      );
      addTearDown(() async {
        if (!ready.isCompleted) ready.complete();
        if (!details.isClosed) await details.close();
      });
    });

    test(
      'waits once, then reads before and after installing the watch',
      () async {
        final load = details.initByPayjoinId(session.id);
        await pumpEventQueue();
        expect(waits, 1);
        expect(details.state.isLoading, isTrue);
        expect(sessions.reads, isEmpty);
        expect(sessions.watches, 0);

        ready.complete();
        await load;
        expect(details.state.payjoin, same(session));
        expect(details.state.loadFailure, isNull);
        expect(sessions.reads, [session.id, session.id]);
        expect(sessions.watches, 1);
      },
    );

    test(
      'a failure after reopening reads only once and starts no watch',
      () async {
        sessions.readFailure = const PayjoinStorageFailure(
          'fixture read failure',
        );
        final load = details.initByPayjoinId(session.id);
        ready.complete();
        await load;

        expect(details.state.loadFailure, isA<TransactionUnexpectedFailure>());
        expect(sessions.reads, [session.id]);
        expect(sessions.watches, 0);
      },
    );

    test('close during readiness issues no lookup or state emission', () async {
      final states = <TransactionDetailsState>[];
      final subscription = details.stream.listen(states.add);
      addTearDown(subscription.cancel);
      final load = details.initByPayjoinId(session.id);
      await details.close();
      ready.complete();
      await load;

      expect(states, isEmpty);
      expect(sessions.reads, isEmpty);
      expect(sessions.watches, 0);
    });

    test(
      'refresh during readiness installs only the current watcher',
      () async {
        final initial = details.initByPayjoinId(session.id);
        final refreshed = details.refresh();
        ready.complete();
        await Future.wait([initial, refreshed]);

        expect(waits, 2);
        expect(sessions.reads, [session.id, session.id]);
        expect(sessions.watches, 1);
        expect(details.state.payjoin, same(session));
      },
    );

    test(
      'close during readiness also prevents a transaction-ID lookup',
      () async {
        final load = details.initByPayjoinTxId('tx', walletId: 'wallet');
        await details.close();
        ready.complete();
        await load;

        expect(sessions.txLookups, 0);
        expect(sessions.reads, isEmpty);
        expect(sessions.watches, 0);
      },
    );

    for (final close in [false, true]) {
      for (final fails in [false, true]) {
        test(
          'ignores replaced transaction-ID lookup (close: $close, failure: $fails)',
          () async {
            final result =
                Completer<Result<List<PayjoinSession>, PayjoinFailure>>();
            sessions.txLookup = result.future;
            final stale = details.initByPayjoinTxId('tx', walletId: 'wallet');
            ready.complete();
            await pumpEventQueue();
            expect(sessions.txLookups, 1);
            if (close) {
              await details.close();
            } else {
              await details.initByPayjoinId(session.id);
            }
            final current = details.state;

            result.complete(
              fails
                  ? const Err(
                      PayjoinStorageFailure('fixture transaction lookup'),
                    )
                  : Ok([senderSession(PayjoinStatus.started)]),
            );
            await stale;

            expect(details.state, same(current));
            expect(sessions.reads, close ? isEmpty : [session.id, session.id]);
            expect(sessions.watches, close ? 0 : 1);
          },
        );
      }
    }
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
        when(() => walletEvents.execute(txId: 'tx', walletId: 'wallet'))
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

  group('an order waiting for its payment', () {
    testWidgets('is read once, just after its deadline', (tester) async {
      final waiting =
          (sellOrder(
            payin: OrderPayinStatus.awaitingPayment,
          ) as SellOrder).copyWith(
            confirmationDeadline: clock.now().add(const Duration(minutes: 1)),
          );
      when(() => orders.execute(waiting.orderId))
          .thenAnswer((_) async => Ok(waiting));
      await cubit.initByOrderId(waiting.orderId);
      verify(() => orders.execute(waiting.orderId)).called(1);

      await tester.pump(const Duration(minutes: 1));
      verifyNever(() => orders.execute(waiting.orderId));

      final expired = waiting.copyWith(orderStatus: OrderStatus.expired);
      when(() => orders.execute(waiting.orderId))
          .thenAnswer((_) async => Ok(expired));
      await tester.pump(TransactionDetailsCubit.deadlineGrace);
      verify(() => orders.execute(waiting.orderId)).called(1);
      expect(cubit.state.transaction?.order?.orderStatus, OrderStatus.expired);

      // Nothing is polled after.
      await tester.pump(const Duration(minutes: 10));
      verifyNever(() => orders.execute(waiting.orderId));
    });

    testWidgets('that the exchange has not expired yet is not read again', (
      tester,
    ) async {
      final waiting =
          (sellOrder(
            payin: OrderPayinStatus.awaitingPayment,
          ) as SellOrder).copyWith(
            confirmationDeadline: clock.now().add(const Duration(seconds: 1)),
          );
      when(() => orders.execute(waiting.orderId))
          .thenAnswer((_) async => Ok(waiting));
      await cubit.initByOrderId(waiting.orderId);
      await tester.pump(
        const Duration(seconds: 1) + TransactionDetailsCubit.deadlineGrace,
      );
      verify(() => orders.execute(waiting.orderId)).called(2);
      await tester.pump(const Duration(minutes: 10));
      verifyNever(() => orders.execute(waiting.orderId));
    });
  });

  group('order actions', () {
    final expired = (sellOrder(
      payin: OrderPayinStatus.awaitingPayment,
    ) as SellOrder).copyWith(orderStatus: OrderStatus.expired);
    setUpAll(() => registerFallbackValue(expired));
    setUp(() => cubit.showOrder(expired));

    test('a new price replaces the expired order on screen', () async {
      final fresh = expired.copyWith(orderStatus: OrderStatus.inProgress);
      when(() => refreshOrder.execute(any()))
          .thenAnswer((_) async => Ok(fresh));
      final asked = cubit.refreshOrderPrice();
      expect(cubit.state.isOrderActionRunning, isTrue);
      // A second tap asks for nothing.
      expect(await cubit.refreshOrderPrice(), isNull);
      expect(
        await asked,
        isA<Ok<Order, TransactionFailure>>().having(
          (r) => r.value,
          'value',
          fresh,
        ),
      );
      expect(cubit.state.transaction?.order, fresh);
      expect(cubit.state.isOrderActionRunning, isFalse);
      verify(() => refreshOrder.execute(any())).called(1);
    });

    test('a refused refresh keeps the order and says why', () async {
      when(() => refreshOrder.execute(any())).thenAnswer(
        (_) async => const Err(TransactionOrderNotRefreshableFailure()),
      );
      expect(
        await cubit.refreshOrderPrice(),
        isA<Err<Order, TransactionFailure>>(),
      );
      expect(cubit.state.transaction?.order, expired);
      expect(cubit.state.failure, isA<TransactionOrderNotRefreshableFailure>());
      expect(cubit.state.isOrderActionRunning, isFalse);
    });

    test('a failed refresh is answered once, not kept on screen', () async {
      when(() => refreshOrder.execute(any()))
          .thenAnswer((_) async => const Err(TransactionOrderActionFailure()));
      expect(
        await cubit.refreshOrderPrice(),
        isA<Err<Order, TransactionFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<TransactionOrderActionFailure>(),
        ),
      );
      expect(cubit.state.transaction?.order, expired);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.isOrderActionRunning, isFalse);
    });

    test('a failed cancel is answered once, not kept on screen', () async {
      when(() => cancelOrder.execute('sell'))
          .thenAnswer((_) async => const Err(TransactionOrderActionFailure()));
      expect(await cubit.cancelOrder(), isA<Err<Order, TransactionFailure>>());
      expect(cubit.state.transaction?.order, expired);
      expect(cubit.state.failure, isNull);
    });

    test('a cancelled order shows at once', () async {
      final cancelled = expired.copyWith(orderStatus: OrderStatus.canceled);
      when(() => cancelOrder.execute('sell'))
          .thenAnswer((_) async => Ok(cancelled));
      await cubit.cancelOrder();
      expect(cubit.state.transaction?.order, cancelled);
    });
  });
}
