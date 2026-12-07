import 'dart:io';

import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:swaps/swaps.dart';
import 'package:mocktail/mocktail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

class _Rows extends Mock implements SwapRowStore {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSecureStoragePlatform storage;
  late _Rows rows;
  late SwapStorage store;
  late SwapKeychain keychain;
  setUp(() {
    storage = FakeSecureStoragePlatform()..install();
    keychain = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => Directory.systemTemp.path,
    ).swapKeychain;
    rows = _Rows();
    when(() => rows.fetchNetworkCodes(any())).thenAnswer((_) async => {});
    store = SwapStorage(rows: rows, secrets: keychain);
  });
  test('the engine reaches exactly its own legacy entries', () async {
    storage.entries['swap_master_key_index_f00dbabe'] = '7';
    expect(await store.getSwapKeyIndex('f00dbabe'), 7);
    await store.setSwapKeyIndex('f00dbabe', 8);
    expect(storage.entries['swap_master_key_index_f00dbabe'], '8');
    storage.entries['swap_bitcoinMainnet_abc'] = 'blob';
    storage.entries['swap_liquidMainnet_abc'] = 'blob';
    storage.entries['swap_abc'] = 'legacy-blob';
    await store.deleteFromSecureStorage(BitcoinNetwork.mainnet, 'abc');
    expect(storage.entries.containsKey('swap_bitcoinMainnet_abc'), false);
    expect(storage.entries['swap_liquidMainnet_abc'], 'blob');
    expect(
      storage.entries['swap_abc'],
      'legacy-blob',
      reason: 'no row claims the id, so no network owns its published blob',
    );
    expect(storage.entries['swap_master_key_index_f00dbabe'], '8');
  });

  test('a published blob is adopted only for its row network', () async {
    final rows = _Rows();
    store = SwapStorage(rows: rows, secrets: keychain);
    when(() => rows.fetchNetworkCodes('abc'))
        .thenAnswer((_) async => {'bitcoinTestnet'});
    storage.entries['swap_abc'] = 'not-a-native-blob';

    expect(
      await store.readSwapBlob(
        BitcoinNetwork.testnet,
        'abc',
        onLoad: (blob) => blob,
      ),
      'not-a-native-blob',
    );
    expect(storage.entries['swap_bitcoinTestnet_abc'], 'not-a-native-blob');
    expect(storage.entries.containsKey('swap_abc'), isFalse);
  });

  test('foreign entries are refused before storage access', () async {
    for (final key in [
      'securityKey',
      'seed_f00dbabe',
      'exchange_api_key',
      'com.bullbitcoin.secrets/dek/swaps/main',
    ]) {
      expect(() => keychain.read(key), throwsArgumentError);
      expect(() => keychain.write(key, 'x'), throwsArgumentError);
      expect(() => keychain.delete(key), throwsArgumentError);
    }
    expect(storage.reads, 0);
    expect(storage.entries, isEmpty);
  });
  test(
    'locked reads and failed writes propagate through the engine port',
    () async {
      storage.locked = true;
      await expectLater(store.getSwapKeyIndex('abc'), throwsException);
      storage.writesFail = true;
      await expectLater(store.setSwapKeyIndex('abc', 1), throwsException);
      await expectLater(
        store.deleteSwapMasterKey(
          BoltzNetwork.mainnet,
          walletFingerprint: 'abc',
        ),
        throwsException,
      );
      expect(storage.entries, isEmpty);
    },
  );
}
