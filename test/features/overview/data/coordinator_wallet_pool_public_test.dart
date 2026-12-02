import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:overview/overview.dart';
import 'package:overview/setup.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final bitcoinWallets = [
    for (var index = 0; index < 6; index++)
      WalletKey(id: 'btc-$index', network: BitcoinNetwork.mainnet),
  ];
  final liquidWallets = [
    for (var index = 0; index < 2; index++)
      WalletKey(id: 'liquid-$index', network: LiquidNetwork.mainnet),
  ];

  SyncCoordinator<WalletKey, SyncFailure> coordinatorFor({
    required List<WalletKey> bitcoin,
    required List<WalletKey> liquid,
    required Future<void> Function(WalletKey wallet) syncWallet,
    Future<void> Function()? syncSwaps,
    int maxConcurrentWallets = SyncCoordinator.defaultMaxConcurrentWallets,
  }) {
    final coordinator = SyncCoordinator<WalletKey, SyncFailure>(
      walletKey: (key) => key,
      classifyFailure: (failure) =>
          (empty: failure is SyncNotFoundFailure, code: failure.logCode),
      maxConcurrentWallets: maxConcurrentWallets,
      getWallets: ({onlyBitcoin, onlyLiquid}) async =>
          Ok(WalletRead(onlyBitcoin == true ? bitcoin : liquid)),
      syncWallet: (
        wallet, {
        discover = false,
        allowInitialScan = true,
        reason = SyncReason.auto,
      }) => syncWallet(wallet),
      syncSwaps: syncSwaps,
    );
    addTearDown(coordinator.dispose);
    return coordinator;
  }

  test('default limit keeps four wallets in flight', () async {
    final gates = {
      for (final wallet in bitcoinWallets) wallet: Completer<void>(),
    };
    final started = <WalletKey>[];
    final inFlight = <WalletKey>{};
    Completer<void> gateFor(WalletKey wallet) {
      final gate = gates[wallet];
      if (gate == null) throw StateError('missing gate for ${wallet.id}');
      return gate;
    }

    final coordinator = coordinatorFor(
      bitcoin: bitcoinWallets,
      liquid: const [],
      syncWallet: (wallet) async {
        started.add(wallet);
        inFlight.add(wallet);
        await gateFor(wallet).future;
        inFlight.remove(wallet);
      },
    );

    expect(SyncCoordinator.defaultMaxConcurrentWallets, 4);
    final sync = coordinator.sync(only: {SyncKind.bitcoin});
    await pumpEventQueue();
    expect(started, bitcoinWallets.take(4));
    expect(inFlight, hasLength(4));

    gateFor(bitcoinWallets.first).complete();
    await pumpEventQueue();
    expect(started, hasLength(5));
    expect(started[4], bitcoinWallets[4]);
    expect(inFlight, hasLength(4));

    for (final gate in gates.values) {
      if (!gate.isCompleted) gate.complete();
    }
    await sync;
    expect(started, hasLength(6));
  });

  test('one wallet slot reproduces serial order', () async {
    final wallets = bitcoinWallets.take(3).toList();
    final gates = {for (final wallet in wallets) wallet: Completer<void>()};
    final started = <WalletKey>[];
    final inFlight = <WalletKey>{};
    Completer<void> gateFor(WalletKey wallet) {
      final gate = gates[wallet];
      if (gate == null) throw StateError('missing gate for ${wallet.id}');
      return gate;
    }

    final coordinator = coordinatorFor(
      bitcoin: wallets,
      liquid: const [],
      maxConcurrentWallets: 1,
      syncWallet: (wallet) async {
        started.add(wallet);
        inFlight.add(wallet);
        await gateFor(wallet).future;
        inFlight.remove(wallet);
      },
    );

    final sync = coordinator.sync(only: {SyncKind.bitcoin});
    await pumpEventQueue();
    expect(started, [wallets.first]);
    expect(inFlight, hasLength(1));

    for (final wallet in wallets) {
      expect(started.last, wallet);
      expect(inFlight, hasLength(1));
      gateFor(wallet).complete();
      await pumpEventQueue();
    }
    await sync;
    expect(started, wallets);
  });

  test(
    'bitcoin and liquid share the pool and later kinds wait for both',
    () async {
      final wallets = [...bitcoinWallets.take(2), ...liquidWallets];
      final gates = {for (final wallet in wallets) wallet: Completer<void>()};
      final started = <WalletKey>[];
      final inFlight = <WalletKey>{};
      final failure = Exception('liquid backend detail');
      var swaps = 0;
      Completer<void> gateFor(WalletKey wallet) {
        final gate = gates[wallet];
        if (gate == null) throw StateError('missing gate for ${wallet.id}');
        return gate;
      }

      final coordinator = coordinatorFor(
        bitcoin: bitcoinWallets.take(2).toList(),
        liquid: liquidWallets,
        syncSwaps: () async => swaps++,
        syncWallet: (wallet) async {
          started.add(wallet);
          inFlight.add(wallet);
          await gateFor(wallet).future;
          inFlight.remove(wallet);
          if (wallet.network is LiquidNetwork) throw failure;
        },
      );

      final sync = coordinator.sync(
        only: {SyncKind.bitcoin, SyncKind.liquid, SyncKind.swaps},
      );
      await pumpEventQueue();
      expect(inFlight, wallets.toSet());
      expect(started, unorderedEquals(wallets));
      expect(swaps, 0);

      for (final gate in gates.values) {
        gate.complete();
      }
      await expectLater(
        sync,
        throwsA(
          isA<SyncCoordinatorException>().having(
            (error) => error.failures.keys,
            'failures',
            [SyncKind.liquid],
          ),
        ),
      );
      expect(swaps, 1);
    },
  );

  test(
    'a failed wallet does not strand the others and fails the pass last',
    () async {
      final wallets = bitcoinWallets.take(3).toList();
      final gates = {for (final wallet in wallets) wallet: Completer<void>()};
      final started = <WalletKey>[];
      final failure = Exception('wallet backend detail');
      var failing = true;
      Completer<void> gateFor(WalletKey wallet) {
        final gate = gates[wallet];
        if (gate == null) throw StateError('missing gate for ${wallet.id}');
        return gate;
      }

      final coordinator = coordinatorFor(
        bitcoin: wallets,
        liquid: const [],
        syncWallet: (wallet) async {
          started.add(wallet);
          await gateFor(wallet).future;
          if (failing && wallet == wallets[1]) throw failure;
        },
      );

      Object? reported;
      var settled = false;
      final sync = coordinator
          .sync(only: {SyncKind.bitcoin})
          .then<void>(
            (_) => settled = true,
            onError: (Object error) {
              reported = error;
              settled = true;
            },
          );
      await pumpEventQueue();
      expect(started, wallets);
      gateFor(wallets.first).complete();
      gateFor(wallets.last).complete();
      await pumpEventQueue();
      expect(settled, isFalse);

      gateFor(wallets[1]).complete();
      await sync;
      expect(settled, isTrue);
      expect(reported, isA<SyncCoordinatorException>());
      expect(
        (reported as SyncCoordinatorException).failures[SyncKind.bitcoin],
        same(failure),
      );

      failing = false;
      await coordinator.sync(only: {SyncKind.bitcoin});
      expect(started, hasLength(6));
    },
  );

  test('zero wallet slots is rejected', () {
    expect(
      () => SyncCoordinator<WalletKey, SyncFailure>(
        walletKey: (key) => key,
        classifyFailure: (failure) =>
            (empty: failure is SyncNotFoundFailure, code: failure.logCode),
        getWallets: ({onlyBitcoin, onlyLiquid}) async =>
            Ok(WalletRead<WalletKey, SyncFailure>([])),
        syncWallet: (
          _, {
          discover = false,
          allowInitialScan = true,
          reason = SyncReason.auto,
        }) async {},
        maxConcurrentWallets: 0,
      ),
      throwsArgumentError,
    );
  });
}
