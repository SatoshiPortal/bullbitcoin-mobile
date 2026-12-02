import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;

import 'support/real_swap_backends.dart';

import 'package:rust_bindings/boltz.dart' as native;
import 'package:mocktail/mocktail.dart';

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/db/drift_swap_row_store.dart';
import 'package:swaps/src/util.dart';
import 'package:test/test.dart';

class _BtcSwap extends Mock implements native.BtcLnSwap {}

class _LiquidSwap extends Mock implements native.LbtcLnSwap {}

class _ChainSwap extends Mock implements native.ChainSwap {}

class _Keychain extends ReproKeychainBackend {
  final keysRead = <String>[];
  final firstCounterRead = Completer<void>();
  final releaseCounterRead = Completer<void>();
  bool holdFirstCounterRead = false;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    keysRead.add(key);
    final snapshot = values[key];
    if (holdFirstCounterRead &&
        key.startsWith('swap_master_key_index_') &&
        !firstCounterRead.isCompleted) {
      firstCounterRead.complete();
      await releaseCounterRead.future;
    }
    return snapshot;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('one store serializes allocation authority per fingerprint', () async {
    final directory = await Directory.systemTemp.createTemp('swap-scope-');
    final db = BoltzSwapsDatabase(
      NativeDatabase(File('${directory.path}/swaps.sqlite')),
    );
    addTearDown(() async {
      await db.close();
      await directory.delete(recursive: true);
    });
    final keychain = _Keychain();
    final storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: keychain.capability,
    );
    await storage.setSwapKeyIndex('00000001', 0);
    keychain.holdFirstCounterRead = true;
    final oldCreateRange = storage.reserveSwapKeyIndex('00000001', 2, 0);
    await keychain.firstCounterRead.future;
    final newCreateRange = storage.reserveSwapKeyIndex('00000001', 1, 0);
    await pumpEventQueue();
    keychain.releaseCounterRead.complete();
    final oldStart = await oldCreateRange;
    final newStart = await newCreateRange;
    expect(
      {oldStart, oldStart + 1}.contains(newStart),
      isFalse,
      reason: 'A concurrent creation must never reuse a child-key range',
    );
    expect(await storage.getSwapKeyIndex('00000001'), 3);
    expect(
      keychain.values.keys.where(
        (key) => key.startsWith('swap_master_key_index_'),
      ),
      ['swap_master_key_index_00000001'],
    );
  });

  test('blob reads and deletes use the network-qualified namespace', () async {
    final db = BoltzSwapsDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final keychain = _Keychain();
    final storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: keychain.capability,
    );
    await expectLater(
      storage.readSwapBlob(
        BitcoinNetwork.mainnet,
        'public-id',
        onLoad: (blob) => blob,
      ),
      throwsA(isA<SwapsException>()),
    );
    expect(keychain.keysRead.last, 'swap_bitcoinMainnet_public-id');

    keychain.values['swap_bitcoinMainnet_public-id'] = 'bitcoin-placeholder';
    keychain.values['swap_liquidMainnet_public-id'] = 'liquid-placeholder';
    await storage.deleteFromSecureStorage(BitcoinNetwork.mainnet, 'public-id');
    expect(
      keychain.values['swap_liquidMainnet_public-id'],
      'liquid-placeholder',
    );
    expect(
      keychain.values.containsKey('swap_bitcoinMainnet_public-id'),
      isFalse,
    );
  });

  test(
    'all three native blob writers use the network-qualified namespace',
    () async {
      final db = BoltzSwapsDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final keychain = _Keychain();
      final storage = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: keychain.capability,
      );
      final btc = _BtcSwap();
      final liquid = _LiquidSwap();
      final chain = _ChainSwap();
      when(() => btc.id).thenReturn('btc');
      when(btc.toJson).thenAnswer((_) async => '{}');
      when(() => liquid.id).thenReturn('liquid');
      when(liquid.toJson).thenAnswer((_) async => '{}');
      when(() => chain.id).thenReturn('chain');
      when(chain.toJson).thenAnswer((_) async => '{}');
      await storage.storeBtcLnSwap(BitcoinNetwork.regtest, btc);
      await storage.storeLbtcLnSwap(LiquidNetwork.regtest, liquid);
      await storage.storeChainSwap(BitcoinNetwork.regtest, chain);
      expect(keychain.values.keys.toSet(), {
        'swap_bitcoinRegtest_btc',
        'swap_liquidRegtest_liquid',
        'swap_bitcoinRegtest_chain',
      });
    },
  );
}
