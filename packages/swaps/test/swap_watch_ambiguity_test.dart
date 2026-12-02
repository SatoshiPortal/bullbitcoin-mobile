import 'package:drift/native.dart';

import 'package:flutter_test/flutter_test.dart'
    show TestWidgetsFlutterBinding, pumpEventQueue;
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode;
import 'package:swaps/src/util.dart' show SwapAmbiguousIdentityException;
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

/// A swap id names no chain. When both candidate chains of one environment
/// hold it, the store cannot say which row a change belongs to, so the watch
/// must refuse the id instead of forwarding whichever chain spoke last.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const id = 'watchshared1';
  const bitcoin = BitcoinNetwork.mainnet;
  const liquid = LiquidNetwork.mainnet;
  final networks = <Network>{bitcoin, liquid};

  late BoltzSwapsDatabase db;
  late SwapStorage storage;

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: ReproKeychainBackend().capability,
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

  test('a watch started before any row emits the row that arrives', () async {
    final events = <SwapModel>[];
    final subscription = storage.watchAny(networks, id).listen(events.add);
    addTearDown(subscription.cancel);

    await pumpEventQueue();
    expect(events, isEmpty, reason: 'no row claims the id yet');

    await storage.store(row(bitcoin));
    await pumpEventQueue();
    await pumpEventQueue();

    expect(
      [for (final model in events) model.network],
      [bitcoin.persistenceCode],
    );
  });

  test(
    'a second candidate row ends the watch with an ambiguity error',
    () async {
      final events = <SwapModel>[];
      final errors = <Object>[];
      var done = false;
      final subscription = storage
          .watchAny(networks, id)
          .listen(events.add, onError: errors.add, onDone: () => done = true);
      addTearDown(subscription.cancel);

      await storage.store(row(bitcoin));
      await pumpEventQueue();
      await pumpEventQueue();
      expect(
        [for (final model in events) model.network],
        [bitcoin.persistenceCode],
      );

      // The same id now exists on the other candidate chain: no chain can be
      // preferred, and a consumer must not receive either row as "the" swap.
      await storage.store(row(liquid));
      await pumpEventQueue();
      await pumpEventQueue();

      expect(errors, [
        isA<SwapAmbiguousIdentityException>(),
      ], reason: 'a shared id is refused on the stream, like fetchUnique does');
      expect(
        done,
        isTrue,
        reason: 'the watch stops instead of picking a chain',
      );
      expect(
        [for (final model in events) model.network],
        [bitcoin.persistenceCode],
        reason: 'the shared id must never be emitted from an arbitrary chain',
      );

      // While the duplicate stays, further changes emit nothing at all.
      await storage.store(row(bitcoin, status: 'paid'));
      await pumpEventQueue();
      await pumpEventQueue();
      expect(events, hasLength(1));
    },
  );

  /// A row that exists before the subscription must not turn the watch into a
  /// single-chain watch: the other candidate chain can gain the same id later,
  /// and only an environment-wide watch notices it.
  test('a row stored before the watch cannot hide a later duplicate', () async {
    final store = SwapStoreImpl(
      storage: storage,
      environment: NetworkEnv.mainnet,
    );
    await storage.store(row(bitcoin));

    final events = <Swap>[];
    final errors = <Object>[];
    var done = false;
    final subscription = store
        .watch(id)
        .listen(events.add, onError: errors.add, onDone: () => done = true);
    addTearDown(subscription.cancel);

    await pumpEventQueue();
    await pumpEventQueue();
    expect(
      [for (final swap in events) swap.network],
      [bitcoin],
      reason: 'the unique row is emitted from its own chain',
    );
    expect(done, isFalse);

    // The id now exists on the other candidate chain of the environment.
    await storage.store(row(liquid));
    await pumpEventQueue();
    await pumpEventQueue();

    expect(errors, [isA<SwapAmbiguousIdentityException>()]);
    expect(done, isTrue, reason: 'the watch stops instead of picking a chain');
    expect(events, hasLength(1), reason: 'no duplicate row is ever emitted');

    // While the duplicate stays, further changes emit nothing at all.
    await storage.store(row(bitcoin, status: 'paid'));
    await pumpEventQueue();
    await pumpEventQueue();
    expect(events, hasLength(1));
    expect(errors, hasLength(1));
  });
}
