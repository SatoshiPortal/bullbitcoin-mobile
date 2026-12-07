import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;

import 'support/real_swap_backends.dart';

import 'package:swaps/src/data/models/boltz_network.dart';
import 'package:swaps/src/data/models/swap_master_key_model.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/db/drift_swap_row_store.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'deleting a master key preserves the shared fingerprint high-water mark',
    () async {
      final db = BoltzSwapsDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final keychain = ReproKeychainBackend();
      final store = SwapStorage(
        rows: DriftSwapRowStore(db),
        secrets: keychain.capability,
      );
      await store.storeSwapMasterKey(
        const SwapMasterKeyModel(
          xprv: '',
          xpub: '',
          mnemonic: '',
          network: 'testnet',
          fingerprint: '00000001',
        ),
        walletFingerprint: '00000002',
      );
      final usedStart = await store.reserveSwapKeyIndex('00000001', 2, 0);
      await store.deleteSwapMasterKey(
        BoltzNetwork.testnet,
        walletFingerprint: '00000002',
      );
      final next = await store.reserveSwapKeyIndex('00000001', 1, 0);
      expect(next, greaterThan(usedStart + 1));
      expect(await store.getSwapKeyIndex('00000001'), 3);
      expect(
        await store.swapMasterKeyExists(
          BoltzNetwork.testnet,
          walletFingerprint: '00000002',
        ),
        isFalse,
      );
    },
  );
}
