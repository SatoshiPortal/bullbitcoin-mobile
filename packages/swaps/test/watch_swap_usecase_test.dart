import 'dart:async';

import 'package:drift/native.dart';

import 'package:flutter_test/flutter_test.dart'
    show TestWidgetsFlutterBinding, pumpEventQueue;
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        Err,
        Failure,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode,
        Ok,
        Result;
import 'package:mocktail/mocktail.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockSwapStore extends Mock implements SwapStore {}

/// The value an [Ok] carries; an [Err] fails the test, naming the failure.
T _valueOf<T, F extends Failure>(Result<T, F> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('expected an Ok, got ${failure.runtimeType}'),
};

/// The failure an [Err] carries; an [Ok] fails the test.
F _failureOf<T, F extends Failure>(Result<T, F> result) => switch (result) {
  Ok() => fail('expected an Err, got a swap'),
  Err(:final failure) => failure,
};

/// The store's watch is a throwing stream: a swap id that both chains of one
/// environment hold ends it with `SwapAmbiguousIdentityException`, and a failed
/// read ends it with an infrastructure error. [WatchSwapUsecase] is the
/// boundary that turns those into the engine's modeled failure, so no consumer
/// receives an untyped stream error. Both arrival orders are covered: the id is
/// already ambiguous when the watch starts, and it becomes ambiguous while the
/// watch is open (the `watchAny` path).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const id = 'watchshared1';
  const bitcoin = BitcoinNetwork.mainnet;
  const liquid = LiquidNetwork.mainnet;

  late BoltzSwapsDatabase db;
  late SwapStorage storage;
  late WatchSwapUsecase usecase;

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: ReproKeychainBackend().capability,
    );
    usecase = WatchSwapUsecase(
      SwapStoreImpl(storage: storage, environment: NetworkEnv.mainnet),
    );
  });

  tearDown(() => db.close());

  SwapModel row(Network network, {String status = 'pending'}) =>
      SwapModel.lnReceive(
        id: id,
        type: SwapType.lightningToBitcoin.name,
        status: status,
        network: network.persistenceCode,
        keyIndex: 0,
        creationTime: 0,
        receiveWalletId: 'public-wallet',
        invoice: 'public-invoice',
      );

  test('an id both chains hold is reported as one typed failure', () async {
    await storage.store(row(bitcoin));
    await storage.store(row(liquid));

    final List<Result<Swap, SwapsFailure>> results = await usecase
        .execute(id)
        .toList();

    expect(results, hasLength(1), reason: 'a refused id emits no swap');
    expect(
      results.single,
      isA<Err<Swap, SwapsFailure>>(),
      reason: 'the refused id must never be forwarded from one chain',
    );
    expect(_failureOf(results.single), isA<SwapsStorageFailure>());
  });

  test('a duplicate row ends an open watch with one typed failure', () async {
    final List<Result<Swap, SwapsFailure>> results = [];
    final errors = <Object>[];
    var done = false;

    final subscription = usecase
        .execute(id)
        .listen(results.add, onError: errors.add, onDone: () => done = true);
    addTearDown(subscription.cancel);

    await pumpEventQueue();
    expect(results, isEmpty, reason: 'no row claims the id yet');

    await storage.store(row(bitcoin));
    await pumpEventQueue();
    await pumpEventQueue();
    expect(
      results,
      hasLength(1),
      reason: 'the row that owns the id is emitted while it is unique',
    );
    expect(_valueOf(results.first).id, id);

    // The same id now exists on the other candidate chain: no chain can be
    // preferred, so the watch must end with a typed failure and stop.
    await storage.store(row(liquid));
    await pumpEventQueue();
    await pumpEventQueue();

    expect(
      errors,
      isEmpty,
      reason: 'a refused id is a value, never a stream error',
    );
    expect(done, isTrue, reason: 'the watch stops instead of picking a chain');
    expect(results, hasLength(2));
    expect(results.last, isA<Err<Swap, SwapsFailure>>());
    expect(_failureOf(results.last), isA<SwapsStorageFailure>());

    // While the duplicate stays, the ended watch emits nothing more.
    await storage.store(row(bitcoin, status: 'paid'));
    await pumpEventQueue();
    await pumpEventQueue();
    expect(results, hasLength(2));
    expect(errors, isEmpty);
  });

  test('the unique row keeps flowing as a success', () async {
    final List<Result<Swap, SwapsFailure>> results = [];
    final subscription = usecase.execute(id).listen(results.add);

    await pumpEventQueue();
    await storage.store(row(bitcoin));
    await pumpEventQueue();
    await pumpEventQueue();

    expect(results, hasLength(1));
    expect(
      _valueOf(results.single),
      isA<Swap>().having((swap) => swap.id, 'id', id),
    );
    await subscription.cancel().timeout(
      const Duration(seconds: 5),
      onTimeout: () => fail('cancelling the watch never completed'),
    );
  });

  group('a store that cannot be read', () {
    late _MockSwapStore store;

    setUp(() => store = _MockSwapStore());

    test('an error on the watch ends it with one typed failure', () async {
      when(() => store.watch(id)).thenAnswer(
        (_) => Stream<Swap>.error(SwapsException('no swap store mounted')),
      );
      final List<Result<Swap, SwapsFailure>> results = [];
      final errors = <Object>[];
      var done = false;

      final subscription = WatchSwapUsecase(store)
          .execute(id)
          .listen(results.add, onError: errors.add, onDone: () => done = true);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      expect(errors, isEmpty, reason: 'the failure must be a value');
      expect(done, isTrue);
      expect(results, hasLength(1));
      expect(results.single, isA<Err<Swap, SwapsFailure>>());
      expect(_failureOf(results.single), isA<SwapsFailure>());
    });

    test('a throw on subscribe becomes a typed failure, not a throw', () async {
      when(() => store.watch(id)).thenThrow(SwapsException('no swap store'));

      final List<Result<Swap, SwapsFailure>> results = await WatchSwapUsecase(
        store,
      ).execute(id).toList();

      expect(results, hasLength(1));
      expect(results.single, isA<Err<Swap, SwapsFailure>>());
      expect(_failureOf(results.single), isA<SwapsFailure>());
    });

    /// The store's watch does not always end on an error: `watchAny` forwards a
    /// failed read and keeps watching. The event that follows the failure then
    /// reaches a controller that is already closed, and `add` throws
    /// `StateError` there. The watch must cancel its source as it ends.
    test('events the store emits after an error are dropped, not added to a '
        'closed stream', () async {
      final source = StreamController<Swap>();
      addTearDown(source.close);
      when(() => store.watch(id)).thenAnswer((_) => source.stream);

      final results = <Result<Swap, SwapsFailure>>[];
      final errors = <Object>[];
      final subscription = WatchSwapUsecase(store)
          .execute(id)
          .listen(results.add, onError: errors.add);
      addTearDown(subscription.cancel);

      await pumpEventQueue();
      source
        ..addError(SwapsException('read failed'))
        ..add(
          Swap.lnReceive(
            id: id,
            keyIndex: 0,
            type: SwapType.lightningToBitcoin,
            status: SwapStatus.pending,
            network: bitcoin,
            creationTime: DateTime(2026),
            receiveWalletId: 'public-wallet',
            invoice: 'public-invoice',
          ),
        );
      await pumpEventQueue();
      await pumpEventQueue();

      expect(errors, isEmpty, reason: 'a failed read is a value');
      expect(results, hasLength(1), reason: 'the watch ended at the first Err');
      expect(results.single, isA<Err<Swap, SwapsFailure>>());
    });
  });

  /// The source watch can be slow to cancel (a database watch releasing its
  /// subscription). A consumer awaits `cancel()` to know observation stopped,
  /// so the use case must hand it the source's cancellation instead of
  /// dropping it. The same cancellation is shared when `end()` already started
  /// it, so the source is never cancelled twice and nothing is left unhandled.
  group('cancellation', () {
    late _MockSwapStore store;
    late StreamController<Swap> source;
    late Completer<void> cancelGate;
    var cancelCalls = 0;

    Swap lateSwap() => Swap.lnReceive(
      id: id,
      keyIndex: 0,
      type: SwapType.lightningToBitcoin,
      status: SwapStatus.pending,
      network: bitcoin,
      creationTime: DateTime(2026),
      receiveWalletId: 'public-wallet',
      invoice: 'public-invoice',
    );

    setUp(() {
      store = _MockSwapStore();
      source = StreamController<Swap>();
      cancelGate = Completer<void>();
      cancelCalls = 0;
      source.onCancel = () {
        cancelCalls++;
        return cancelGate.future;
      };
      when(() => store.watch(id)).thenAnswer((_) => source.stream);
    });

    tearDown(() async {
      if (!cancelGate.isCompleted) cancelGate.complete();
      await source.close().catchError((Object _) {
        // The test owns the source; a failed cancellation is the subject
        // of one test and must not fail the teardown of another.
      });
    });

    test('an explicit cancel waits for the source to finish', () async {
      final results = <Result<Swap, SwapsFailure>>[];
      final subscription = WatchSwapUsecase(store)
          .execute(id)
          .listen(results.add);
      await pumpEventQueue();

      var cancelled = false;
      unawaited(subscription.cancel().then((_) => cancelled = true));
      await pumpEventQueue();

      expect(
        cancelled,
        isFalse,
        reason: 'cancel() must complete only once the source has stopped',
      );
      expect(cancelCalls, 1);

      source.add(lateSwap());
      await pumpEventQueue();
      expect(results, isEmpty, reason: 'a cancelled watch forwards no event');

      cancelGate.complete();
      await pumpEventQueue();
      expect(cancelled, isTrue);
    });

    test(
      'a cancel after the watch ended shares its pending cancellation',
      () async {
        final results = <Result<Swap, SwapsFailure>>[];
        Future<void>? cancellation;
        late final StreamSubscription<Result<Swap, SwapsFailure>> subscription;
        subscription = WatchSwapUsecase(store).execute(id).listen((result) {
          results.add(result);
          if (result is Err<Swap, SwapsFailure>) {
            cancellation = subscription.cancel();
          }
        });
        await pumpEventQueue();

        source.addError(SwapsException('read failed'));
        await pumpEventQueue();

        expect(results, hasLength(1));
        expect(results.single, isA<Err<Swap, SwapsFailure>>());

        final pending = cancellation;
        if (pending == null) fail('the watch never cancelled its source');

        var cancelled = false;
        unawaited(pending.then((_) => cancelled = true));
        await pumpEventQueue();

        expect(
          cancelled,
          isFalse,
          reason: 'the cancellation end() started is still in flight',
        );
        expect(cancelCalls, 1, reason: 'the source is cancelled exactly once');

        cancelGate.complete();
        await pumpEventQueue();
        expect(cancelled, isTrue);
      },
    );

    test('a failing source cancellation is never left unhandled', () async {
      final results = <Result<Swap, SwapsFailure>>[];
      final errors = <Object>[];
      var done = false;
      final subscription = WatchSwapUsecase(store)
          .execute(id)
          .listen(results.add, onError: errors.add, onDone: () => done = true);
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      source.addError(SwapsException('read failed'));
      await pumpEventQueue();

      expect(errors, isEmpty, reason: 'a failed read is a value');
      expect(results, hasLength(1));
      expect(results.single, isA<Err<Swap, SwapsFailure>>());

      cancelGate.completeError(StateError('source cancel failed'));
      await pumpEventQueue();

      expect(
        done,
        isTrue,
        reason: 'a failed source release must still end the watch',
      );
      expect(errors, isEmpty);
    });
  });
}
