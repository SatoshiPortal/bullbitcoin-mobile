import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart' show backgroundSwapKeychain;
import 'package:secrets/testing.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/swaps.dart';

import 'support/real_swap_backends.dart';

class _Keychain extends FakeSecureStoragePlatform {
  final readKeys = <String>[];

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) {
    readKeys.add(key);
    return super.read(key: key, options: options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SwapModel receive({
    String id = 'R00000000001',
    String status = 'claimable',
    String? receiveAddress = 'bc1qclaim',
    String? receiveTxid,
    bool wasDirectPayment = false,
  }) => SwapModel.lnReceive(
    id: id,
    type: SwapType.lightningToBitcoin.name,
    status: status,
    network: swapNetworkForType(
      SwapType.lightningToBitcoin,
      NetworkEnv.mainnet,
    ).persistenceCode,
    keyIndex: 0,
    creationTime: DateTime.now().millisecondsSinceEpoch,
    receiveWalletId: 'w-btc',
    invoice: 'lnbc-invoice',
    receiveAddress: receiveAddress,
    receiveTxid: receiveTxid,
    wasDirectPayment: wasDirectPayment,
  );

  group('claim side', () {
    test('a Lightning receive with a stored address and no claim', () {
      expect(BackgroundSwapClaims.claimSide(receive().toEntity()), isTrue);
    });

    test('nothing claimed twice, paid directly or without an address', () {
      for (final model in [
        receive(receiveTxid: 'claim-txid'),
        receive(wasDirectPayment: true),
        receive(receiveAddress: null),
      ]) {
        expect(BackgroundSwapClaims.claimSide(model.toEntity()), isFalse);
      }
    });

    test('an onion Boltz server is never reached without Tor', () {
      expect(
        BackgroundSwapClaims.isOnionHost('http://boltzabc.onion/api'),
        isTrue,
      );
      expect(
        BackgroundSwapClaims.isOnionHost('https://api.boltz.exchange'),
        isFalse,
      );
    });
  });

  group('run', () {
    late BoltzSwapsDatabase db;
    late SwapStorage storage;
    late _Keychain keychain;
    late BackgroundSwapClaims claims;

    setUp(() {
      db = BoltzSwapsDatabase(NativeDatabase.memory());
      keychain = _Keychain()..install();
      keychain.entries['swap_master_key_mainnet'] = 'never-read';
      storage = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: backgroundSwapKeychain(),
      );
      final boltz = BoltzSwapRepository.connect(
        url: 'http://127.0.0.1:1',
        storage: storage,
        environment: NetworkEnv.mainnet,
        electrum: ReproElectrumBackend(),
        lockupChain: ReproChainBackend(),
        newAddressFor: (_) async =>
            throw StateError('A background claim asks no wallet'),
        walletTx: (_, {required walletId}) async => null,
        walletTxs: (_, {bool sync = false}) async => null,
        fastestFee: ({
          required txSize,
          required isLiquid,
          required environment,
        }) async => 1,
        wallets: ({required environment}) async => const [],
        swapMasterKeySource: ({required environment}) async => null,
      );
      claims = BackgroundSwapClaims.over(
        boltz,
        SwapStoreImpl(storage: storage, environment: NetworkEnv.mainnet),
      );
      addTearDown(() async {
        claims.close();
        await db.close();
      });
    });

    test('nothing due is done', () async {
      await storage.store(receive(receiveTxid: 'claim-txid'));

      expect(
        await claims.run(mayContinue: () => true),
        BackgroundSwapClaimsOutcome.done,
      );
    });

    test('a claim that cannot complete is retried, reading only its own '
        'swap secret', () async {
      await storage.store(receive());

      expect(
        await claims.run(mayContinue: () => true),
        BackgroundSwapClaimsOutcome.retry,
      );
      expect(keychain.readKeys, isNotEmpty);
      expect(
        keychain.readKeys.where((key) => key.contains('master_key')),
        isEmpty,
      );
    });

    test('a run out of time is retried before claiming', () async {
      await storage.store(receive());

      expect(
        await claims.run(mayContinue: () => false),
        BackgroundSwapClaimsOutcome.retry,
      );
      expect(keychain.readKeys, isEmpty);
    });
  });
}
