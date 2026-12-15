import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork, Ok;
import 'package:swap_feature/testing.dart';
import 'package:swaps/swaps.dart' show Autoswap;
import 'package:sync/sync.dart' show WalletKey;

class _MockAutoswap extends Mock implements Autoswap {}

void main() {
  test(
    'skips finished Liquid sync while receivingOff is true and runs when false',
    () async {
      final syncs = StreamController<WalletKey>.broadcast();
      final receivingOff = ValueNotifier<bool>(true);
      final autoswap = _MockAutoswap();
      when(() => autoswap.execute(network: LiquidNetwork.testnet))
          .thenAnswer((_) async => const Ok('order'));

      final watcher = AutoswapWatcher(syncs.stream, autoswap, receivingOff)
        ..start();
      addTearDown(() async {
        await watcher.dispose();
        await syncs.close();
        receivingOff.dispose();
      });

      final liquidWallet = WalletKey(
        id: 'liquid',
        network: LiquidNetwork.testnet,
      );

      syncs.add(liquidWallet);
      await pumpEventQueue();
      verifyNever(() => autoswap.execute(network: LiquidNetwork.testnet));

      receivingOff.value = false;
      syncs.add(liquidWallet);
      await pumpEventQueue();
      verify(() => autoswap.execute(network: LiquidNetwork.testnet)).called(1);
    },
  );
}
