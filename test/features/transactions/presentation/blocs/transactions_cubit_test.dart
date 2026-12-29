import 'package:primitives/primitives.dart';

import 'dart:async';

import 'package:transactions/testing.dart';
import 'package:labels/labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockGetTransactionsUsecase extends Mock
    implements GetTransactionsUsecase {}

class _MockRefreshTransactionLabelsUsecase extends Mock
    implements RefreshTransactionLabelsUsecase {}

Transaction _transaction({List<Label> labels = const []}) {
  return Transaction(
    walletTransaction: WalletTransaction(
      walletId: 'wallet-1',
      network: BitcoinNetwork.mainnet,
      direction: WalletTransactionDirection.incoming,
      status: WalletTransactionStatus.confirmed,
      txId: 'txid-1',
      amountSat: 100000,
      feeSat: 0,
      vsize: 141,
      inputs: const [],
      outputs: const [],
      labels: labels,
      isRbf: false,
    ),
  );
}

void main() {
  late _MockGetTransactionsUsecase getTransactionsUsecase;
  late _MockRefreshTransactionLabelsUsecase refreshTransactionLabelsUsecase;
  late TransactionsCubit cubit;
  late int emissions;

  setUp(() {
    getTransactionsUsecase = _MockGetTransactionsUsecase();
    refreshTransactionLabelsUsecase = _MockRefreshTransactionLabelsUsecase();
    cubit = TransactionsCubit(
      getTransactionsUsecase: getTransactionsUsecase,
      refreshTransactionLabelsUsecase: refreshTransactionLabelsUsecase,
      watchStartedWalletSyncsUsecase: const Stream.empty(),
      watchFinishedWalletSyncsUsecase: const Stream.empty(),
    );
    emissions = 0;
    cubit.stream.listen((_) => emissions++);
  });

  tearDown(() async => cubit.close());

  test(
    'exchange-only rejects wallet filters without emitting a change',
    () async {
      final exchange = TransactionsCubit(
        exchangeOnly: true,
        getTransactionsUsecase: getTransactionsUsecase,
        refreshTransactionLabelsUsecase: refreshTransactionLabelsUsecase,
        watchStartedWalletSyncsUsecase: const Stream.empty(),
        watchFinishedWalletSyncsUsecase: const Stream.empty(),
      );
      addTearDown(exchange.close);
      final changes = <Set<TransactionsFilter>>[];
      exchange.stream.listen((state) => changes.add(state.filters));
      exchange.setFilters({TransactionsFilter.receive});
      exchange.setFilters({TransactionsFilter.buy});
      exchange.setFilters({TransactionsFilter.buy});
      exchange.setFilters({TransactionsFilter.send});
      exchange.resetFilters();
      await pumpEventQueue();
      expect(changes, [
        {TransactionsFilter.buy},
        <TransactionsFilter>{},
      ]);
    },
  );

  test('a filter with no matching rows still has activity', () {
    final filtered = TransactionsState(
      transactions: [_transaction()],
      filters: const {TransactionsFilter.send},
    );
    expect(filtered.filteredTransactionsByDay, isEmpty);
    expect(filtered.hasActivity, isTrue);
  });

  test('shows local history while exchange orders are loading', () async {
    final orders = Completer<Result<TransactionHistory, TransactionFailure>>();
    when(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer(
      (_) async => Ok(
        TransactionHistory(
          transactions: [_transaction()],
          exchangeOrders: const ExchangeOrdersPending(),
        ),
      ),
    );
    when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
        .thenAnswer((_) => Stream.fromFuture(orders.future));

    final load = cubit.loadTxs();
    await pumpEventQueue();
    expect(cubit.state.transactions, isNotNull);
    expect(cubit.state.exchangeOrders, isA<ExchangeOrdersPending>());
    orders.complete(
      Ok(
        TransactionHistory(
          transactions: [_transaction()],
          exchangeOrders: const ExchangeOrdersMerged(),
        ),
      ),
    );
    await load;
    expect(cubit.state.exchangeOrders, isA<ExchangeOrdersMerged>());
  });

  test(
    'partials keep syncing, invalidate label reads, and defer the next load',
    () async {
      final local = _transaction();
      final partialRows = [_transaction(), _transaction()];
      final history =
          StreamController<Result<TransactionHistory, TransactionFailure>>();
      addTearDown(history.close);
      final labels = Completer<List<Transaction>>();
      when(
        () => getTransactionsUsecase.execute(
          walletId: null,
          exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
        ),
      ).thenAnswer(
        (_) async => Ok(
          TransactionHistory(
            transactions: [local],
            exchangeOrders: const ExchangeOrdersPending(),
          ),
        ),
      );
      var watches = 0;
      const terminal = Ok<TransactionHistory, TransactionFailure>(
        TransactionHistory(
          transactions: [],
          exchangeOrders: ExchangeOrdersMerged(),
        ),
      );
      when(() => getTransactionsUsecase.watch(walletId: null)).thenAnswer((_) {
        watches++;
        return watches == 1 ? history.stream : Stream.value(terminal);
      });
      when(() => refreshTransactionLabelsUsecase.execute(any()))
          .thenAnswer((_) => labels.future);

      final loading = cubit.loadTxs();
      await pumpEventQueue();
      final refreshing = cubit.refreshLabels();
      cubit.deferReloads();
      final resumed = cubit.resumeReloads();
      history.add(
        Ok(
          TransactionHistory(
            transactions: partialRows,
            exchangeOrders: const ExchangeOrdersPartial(),
          ),
        ),
      );
      await pumpEventQueue();
      expect(cubit.state.exchangeOrders, isA<ExchangeOrdersPartial>());
      expect(cubit.state.isSyncing, isTrue);
      expect(cubit.state.transactions, partialRows);
      expect(watches, 1);

      labels.complete([_transaction()]);
      await refreshing;
      expect(cubit.state.transactions, partialRows);

      history.add(terminal);
      await loading;
      await resumed;
      expect(watches, 2);
      expect(cubit.state.isSyncing, isFalse);
      expect(cubit.state.exchangeOrders, isA<ExchangeOrdersMerged>());
    },
  );

  test(
    'close detaches a watch waiting for the next page and settles the load',
    () async {
      var detached = false;
      final history =
          StreamController<Result<TransactionHistory, TransactionFailure>>(
            onCancel: () => detached = true,
          );
      addTearDown(history.close);
      when(
        () => getTransactionsUsecase.execute(
          walletId: null,
          exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
        ),
      ).thenAnswer(
        (_) async => const Ok(
          TransactionHistory(
            transactions: [],
            exchangeOrders: ExchangeOrdersPending(),
          ),
        ),
      );
      when(() => getTransactionsUsecase.watch(walletId: null))
          .thenAnswer((_) => history.stream);
      final loading = cubit.loadTxs();
      await pumpEventQueue();
      history.add(
        Ok(
          TransactionHistory(
            transactions: [_transaction()],
            exchangeOrders: const ExchangeOrdersPartial(),
          ),
        ),
      );
      await pumpEventQueue();
      expect(cubit.state.exchangeOrders, isA<ExchangeOrdersPartial>());

      await cubit.close();
      await loading;
      expect(detached, isTrue);
      expect(history.isClosed, isFalse);
    },
  );

  test('empty preview remains loading until the full read', () async {
    final full = Completer<Result<TransactionHistory, TransactionFailure>>();
    when(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer(
      (_) async => const Ok(
        TransactionHistory(
          transactions: [],
          exchangeOrders: ExchangeOrdersPending(),
        ),
      ),
    );
    when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
        .thenAnswer((_) => Stream.fromFuture(full.future));
    final load = cubit.loadTxs();
    await pumpEventQueue();
    expect(cubit.state.transactions, isNull);
    full.complete(
      const Ok(
        TransactionHistory(
          transactions: [],
          exchangeOrders: ExchangeOrdersMerged(),
        ),
      ),
    );
    await load;
    expect(cubit.state.transactions, isEmpty);
  });

  test('regtest completes with one local read', () async {
    when(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer(
      (_) async => const Ok(
        TransactionHistory(
          transactions: [],
          exchangeOrders: ExchangeOrdersNotOffered(),
        ),
      ),
    );
    await cubit.loadTxs();
    expect(cubit.state.exchangeOrders, isA<ExchangeOrdersNotOffered>());
    expect(cubit.state.isSyncing, isFalse);
    verify(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).called(1);
    verifyNever(
      () => getTransactionsUsecase.watch(walletId: any(named: 'walletId')),
    );
  });

  test(
    'reload keeps the previous rows until the full read completes',
    () async {
      final original = _transaction();
      cubit.emit(TransactionsState(transactions: [original]));
      final full = Completer<Result<TransactionHistory, TransactionFailure>>();
      when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
          .thenAnswer((_) => Stream.fromFuture(full.future));
      final load = cubit.loadTxs();
      await pumpEventQueue();
      expect(cubit.state.transactions, [original]);
      verifyNever(
        () => getTransactionsUsecase.execute(
          walletId: any(named: 'walletId'),
          exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
        ),
      );
      full.complete(
        Ok(
          TransactionHistory(
            transactions: [original],
            exchangeOrders: const ExchangeOrdersMerged(),
          ),
        ),
      );
      await load;
    },
  );

  test(
    'exchange-only history previews cache until the live read finishes',
    () async {
      final exchangeCubit = TransactionsCubit(
        exchangeOnly: true,
        getTransactionsUsecase: getTransactionsUsecase,
        refreshTransactionLabelsUsecase: refreshTransactionLabelsUsecase,
        watchStartedWalletSyncsUsecase: const Stream.empty(),
        watchFinishedWalletSyncsUsecase: const Stream.empty(),
      );
      addTearDown(exchangeCubit.close);
      final full = Completer<Result<TransactionHistory, TransactionFailure>>();
      when(
        () => getTransactionsUsecase.execute(
          walletId: any(named: 'walletId'),
          exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
        ),
      ).thenAnswer(
        (_) async => const Ok(
          TransactionHistory(
            transactions: [],
            exchangeOrders: ExchangeOrdersCached(),
          ),
        ),
      );
      when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
          .thenAnswer((_) => Stream.fromFuture(full.future));
      final load = exchangeCubit.loadTxs();
      await pumpEventQueue();
      expect(exchangeCubit.state.transactions, isEmpty);
      expect(exchangeCubit.state.exchangeOrders, isA<ExchangeOrdersCached>());
      expect(exchangeCubit.state.isSyncing, isTrue);
      full.complete(
        const Ok(
          TransactionHistory(
            transactions: [],
            exchangeOrders: ExchangeOrdersMerged(),
          ),
        ),
      );
      await load;
      expect(exchangeCubit.state.exchangeOrders, isA<ExchangeOrdersMerged>());
      expect(exchangeCubit.state.isSyncing, isFalse);
    },
  );

  test('late label refresh cannot reinstate the preview', () async {
    final full = Completer<Result<TransactionHistory, TransactionFailure>>();
    final labels = Completer<List<Transaction>>();
    final preview = _transaction();
    final merged = _transaction(
      labels: [Label.tx(id: 1, transactionId: 'txid-1', label: 'merged')],
    );
    when(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer(
      (_) async => Ok(
        TransactionHistory(
          transactions: [preview],
          exchangeOrders: const ExchangeOrdersPending(),
        ),
      ),
    );
    when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
        .thenAnswer((_) => Stream.fromFuture(full.future));
    when(() => refreshTransactionLabelsUsecase.execute(any()))
        .thenAnswer((_) => labels.future);
    final load = cubit.loadTxs();
    await pumpEventQueue();
    final refresh = cubit.refreshLabels();
    full.complete(
      Ok(
        TransactionHistory(
          transactions: [merged],
          exchangeOrders: const ExchangeOrdersMerged(),
        ),
      ),
    );
    await load;
    labels.complete([preview]);
    await refresh;
    expect(cubit.state.transactions, [merged]);
  });

  test('closing during local read prevents the full read', () async {
    final local = Completer<Result<TransactionHistory, TransactionFailure>>();
    when(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer((_) => local.future);
    final load = cubit.loadTxs();
    await cubit.close();
    local.complete(
      Ok(
        TransactionHistory(
          transactions: [_transaction()],
          exchangeOrders: const ExchangeOrdersPending(),
        ),
      ),
    );
    await load;
    verifyNever(
      () => getTransactionsUsecase.watch(walletId: any(named: 'walletId')),
    );
  });

  test('deferred reload waits for merge then reads again', () async {
    final full = Completer<Result<TransactionHistory, TransactionFailure>>();
    var reads = 0;
    when(
      () => getTransactionsUsecase.execute(
        walletId: any(named: 'walletId'),
        exchangeOrdersMode: ExchangeOrdersMode.cachedOnly,
      ),
    ).thenAnswer(
      (_) async => Ok(
        TransactionHistory(
          transactions: [_transaction()],
          exchangeOrders: const ExchangeOrdersPending(),
        ),
      ),
    );
    when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
        .thenAnswer((_) {
          reads++;
          return reads == 1
              ? Stream.fromFuture(full.future)
              : Stream.value(
                  Ok(
                    TransactionHistory(
                      transactions: [_transaction()],
                      exchangeOrders: const ExchangeOrdersMerged(),
                    ),
                  ),
                );
        });
    final load = cubit.loadTxs();
    await pumpEventQueue();
    cubit.deferReloads();
    final resume = cubit.resumeReloads();
    full.complete(
      Ok(
        TransactionHistory(
          transactions: [_transaction()],
          exchangeOrders: const ExchangeOrdersMerged(),
        ),
      ),
    );
    await load;
    await resume;
    expect(reads, 2);
    expect(cubit.state.exchangeOrders, isA<ExchangeOrdersMerged>());
  });

  group('TransactionsCubit.refreshLabels', () {
    test('shows a label added while the details screen was open, without '
        'reloading the transactions', () async {
      cubit.emit(TransactionsState(transactions: [_transaction()]));
      final relabelled = _transaction(
        labels: [Label.tx(id: 1, transactionId: 'txid-1', label: 'rent')],
      );
      when(() => refreshTransactionLabelsUsecase.execute(any()))
          .thenAnswer((_) async => [relabelled]);

      await cubit.refreshLabels();

      expect(cubit.state.transactions?.single.labels?.single.label, 'rent');
      // A local re-read, not a full reload: that one hits the network.
      verifyNever(
        () => getTransactionsUsecase.execute(
          walletId: any(named: 'walletId'),
          sync: any(named: 'sync'),
        ),
      );
    });

    test('emits nothing when no label changed', () async {
      cubit.emit(TransactionsState(transactions: [_transaction()]));
      await pumpEventQueue();
      final emissionsBefore = emissions;
      // The use case hands back the list it was given when nothing changed.
      when(() => refreshTransactionLabelsUsecase.execute(any())).thenAnswer(
        (invocation) async =>
            invocation.positionalArguments.first as List<Transaction>,
      );

      await cubit.refreshLabels();
      await pumpEventQueue();

      expect(emissions, emissionsBefore);
    });

    test('drops its result when a load landed while it was reading', () async {
      cubit.emit(TransactionsState(transactions: [_transaction()]));
      final relabelled = _transaction(
        labels: [Label.tx(id: 1, transactionId: 'txid-1', label: 'rent')],
      );
      final freshlySynced = _transaction(
        labels: [Label.tx(id: 2, transactionId: 'txid-1', label: 'synced')],
      );
      // Hold the label read open so the load can land underneath it.
      final labelRead = Completer<List<Transaction>>();
      when(() => refreshTransactionLabelsUsecase.execute(any()))
          .thenAnswer((_) => labelRead.future);
      when(() => getTransactionsUsecase.watch(walletId: any(named: 'walletId')))
          .thenAnswer(
            (_) => Stream.value(
              Ok(
                TransactionHistory(
                  transactions: [freshlySynced],
                  exchangeOrders: const ExchangeOrdersMerged(),
                ),
              ),
            ),
          );

      final refresh = cubit.refreshLabels();
      await cubit.loadTxs();
      labelRead.complete([relabelled]);
      await refresh;

      // The load's transactions win: they are newer and were hydrated with
      // freshly read labels anyway.
      expect(cubit.state.transactions, [freshlySynced]);
    });

    test('does nothing before the first load', () async {
      await cubit.refreshLabels();
      await pumpEventQueue();

      expect(emissions, 0);
      verifyNever(() => refreshTransactionLabelsUsecase.execute(any()));
    });
  });
}
