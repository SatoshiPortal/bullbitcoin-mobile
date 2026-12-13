import 'package:sync/sync.dart' show WalletKey;
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:primitives/primitives.dart' show Ok, Result;
import 'package:swap_feature/testing.dart';
import 'package:swaps/swaps.dart' show Autoswap, AutoswapFailure;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockExecuteAutoswap extends Mock implements Autoswap {}

WalletKey _wallet({
  required bool liquid,
  LiquidNetwork liquidNetwork = LiquidNetwork.testnet,
}) => WalletKey(
  id: liquid ? 'liquid' : 'bitcoin',
  network: liquid ? liquidNetwork : BitcoinNetwork.testnet,
);

void main() {
  late StreamController<WalletKey> syncs;
  late _MockExecuteAutoswap executeAutoswap;
  late ValueNotifier<bool> sendingOff;
  late AutoswapWatcher watcher;

  setUp(() {
    syncs = StreamController<WalletKey>.broadcast();
    executeAutoswap = _MockExecuteAutoswap();
    sendingOff = ValueNotifier<bool>(false);
    watcher = AutoswapWatcher(syncs.stream, executeAutoswap, sendingOff)
      ..start();
  });

  tearDown(() async {
    await watcher.dispose();
    await syncs.close();
    sendingOff.dispose();
  });

  test('runs only after a Liquid wallet sync', () async {
    when(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .thenAnswer((_) async => const Ok('order'));

    syncs.add(_wallet(liquid: false));
    await pumpEventQueue();
    verifyNever(() => executeAutoswap.execute(network: LiquidNetwork.testnet));

    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();
    verify(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .called(1);
  });

  test('serializes repeated Liquid sync notifications', () async {
    final execution = Completer<Result<String, AutoswapFailure>>();
    when(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .thenAnswer((_) => execution.future);

    syncs.add(_wallet(liquid: true));
    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();

    verify(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .called(1);
    execution.complete(const Ok('order'));
  });

  test('passes the network of the wallet whose sync just completed', () async {
    when(() => executeAutoswap.execute(network: LiquidNetwork.regtest))
        .thenAnswer((_) async => const Ok('order'));
    when(() => executeAutoswap.execute(network: LiquidNetwork.mainnet))
        .thenAnswer((_) async => const Ok('order'));

    syncs.add(_wallet(liquid: true, liquidNetwork: LiquidNetwork.regtest));
    await pumpEventQueue();

    verify(() => executeAutoswap.execute(network: LiquidNetwork.regtest))
        .called(1);
    verifyNever(() => executeAutoswap.execute(network: LiquidNetwork.mainnet));
  });

  test('uses the network of the notification that restarts it', () async {
    when(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .thenAnswer((_) async => const Ok('order'));
    when(() => executeAutoswap.execute(network: LiquidNetwork.regtest))
        .thenAnswer((_) async => const Ok('order'));

    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();
    verify(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .called(1);

    await watcher.dispose();
    watcher.start();
    syncs.add(_wallet(liquid: true, liquidNetwork: LiquidNetwork.regtest));
    await pumpEventQueue();

    // The restarted watcher runs for the network whose wallet synced; it
    // never carries the previous run's network over.
    verify(() => executeAutoswap.execute(network: LiquidNetwork.regtest))
        .called(1);
    verifyNever(() => executeAutoswap.execute(network: LiquidNetwork.testnet));
  });

  test('can restart after its subscription has stopped', () async {
    when(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .thenAnswer((_) async => const Ok('order'));
    await watcher.dispose();
    watcher.start();
    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();
    verify(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .called(1);
  });

  test('does not restart while an admitted execution is draining', () async {
    final execution = Completer<Result<String, AutoswapFailure>>();
    when(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .thenAnswer((_) => execution.future);
    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();
    verify(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .called(1);

    final stopping = watcher.dispose();
    watcher.start();
    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();
    verifyNever(() => executeAutoswap.execute(network: LiquidNetwork.testnet));

    execution.complete(const Ok('order'));
    await stopping;
    watcher.start();
    syncs.add(_wallet(liquid: true));
    await pumpEventQueue();
    verify(() => executeAutoswap.execute(network: LiquidNetwork.testnet))
        .called(1);
  });
}
