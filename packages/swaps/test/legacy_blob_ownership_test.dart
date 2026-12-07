import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, NetworkPersistenceCode;
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _Keychain extends ReproKeychainBackend {
  final keysRead = <String>[];

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) {
    keysRead.add(key);
    return super.read(key: key, options: options);
  }
}

/// The published legacy key names no chain. Every test below seeds real rows
/// so the adoption rule is decided by the rows that claim the id, never by the
/// caller's environment alone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const id = 'abcdef123456';
  const legacyKey = 'swap_$id';

  late BoltzSwapsDatabase db;
  late _Keychain keychain;
  late SwapStorage storage;

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    keychain = _Keychain();
    storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: keychain.capability,
    );
  });

  tearDown(() => db.close());

  SwapModel lnReceive(Network network) => SwapModel.lnReceive(
    id: id,
    type: SwapType.lightningToBitcoin.name,
    status: SwapStatus.pending.name,
    network: network.persistenceCode,
    keyIndex: 0,
    creationTime: 0,
    receiveWalletId: 'public-wallet',
    invoice: 'public-invoice',
  );

  test('a legacy blob claimed by both chains is adopted by neither', () async {
    await storage.store(lnReceive(BitcoinNetwork.mainnet));
    await storage.store(lnReceive(LiquidNetwork.mainnet));
    keychain.values[legacyKey] = 'legacy-json';

    await expectLater(
      storage.readSwapBlob(BitcoinNetwork.mainnet, id, onLoad: (blob) => blob),
      throwsA(anything),
    );

    expect(keychain.values[legacyKey], 'legacy-json');
    expect(
      keychain.values.containsKey('swap_bitcoinMainnet_$id'),
      isFalse,
      reason: 'an id claimed by two rows proves no owner',
    );
    expect(keychain.values.containsKey('swap_liquidMainnet_$id'), isFalse);
  });

  test('deleting one chain keeps a legacy blob of unproven owner', () async {
    await storage.store(lnReceive(BitcoinNetwork.mainnet));
    await storage.store(lnReceive(LiquidNetwork.mainnet));
    keychain.values['swap_bitcoinMainnet_$id'] = 'bitcoin-blob';
    keychain.values[legacyKey] = 'legacy-json';

    await storage.deleteFromSecureStorage(BitcoinNetwork.mainnet, id);

    expect(keychain.values.containsKey('swap_bitcoinMainnet_$id'), isFalse);
    expect(keychain.values.containsKey('swap_liquidMainnet_$id'), isFalse);
    expect(
      keychain.values[legacyKey],
      'legacy-json',
      reason: 'the only copy of the other chain never belongs to this delete',
    );
  });

  test('a regtest row claiming the id blocks adoption', () async {
    await storage.store(lnReceive(BitcoinNetwork.mainnet));
    await storage.store(lnReceive(BitcoinNetwork.regtest));
    keychain.values[legacyKey] = 'legacy-json';
    keychain.values['swap_bitcoinRegtest_$id'] = 'regtest-blob';

    await expectLater(
      storage.readSwapBlob(BitcoinNetwork.mainnet, id, onLoad: (blob) => blob),
      throwsA(anything),
    );

    expect(keychain.values[legacyKey], 'legacy-json');
    expect(keychain.values.containsKey('swap_bitcoinMainnet_$id'), isFalse);
    expect(
      keychain.keysRead.where((key) => key == 'swap_bitcoinRegtest_$id'),
      isEmpty,
      reason: 'a development blob is never read to decide a published one',
    );
  });

  test('regtest never reads the published legacy key', () async {
    await storage.store(lnReceive(BitcoinNetwork.regtest));
    keychain.values[legacyKey] = 'legacy-json';

    await expectLater(
      storage.readSwapBlob(BitcoinNetwork.regtest, id, onLoad: (blob) => blob),
      throwsA(anything),
    );

    expect(keychain.values[legacyKey], 'legacy-json');
    expect(keychain.keysRead, isNot(contains(legacyKey)));
  });

  test('a legacy blob claimed by the other chain is not adopted', () async {
    await storage.store(lnReceive(LiquidNetwork.mainnet));
    keychain.values[legacyKey] = 'legacy-json';

    await expectLater(
      storage.readSwapBlob(BitcoinNetwork.mainnet, id, onLoad: (blob) => blob),
      throwsA(anything),
    );

    expect(keychain.values[legacyKey], 'legacy-json');
    expect(keychain.values.containsKey('swap_bitcoinMainnet_$id'), isFalse);
  });

  test(
    'a single owning row still adopts and removes the legacy blob',
    () async {
      await storage.store(lnReceive(BitcoinNetwork.mainnet));
      keychain.values[legacyKey] = 'legacy-json';

      expect(
        await storage.readSwapBlob(
          BitcoinNetwork.mainnet,
          id,
          onLoad: (blob) => blob,
        ),
        'legacy-json',
      );
      expect(keychain.values['swap_bitcoinMainnet_$id'], 'legacy-json');
      expect(keychain.values.containsKey(legacyKey), isFalse);
    },
  );
}
