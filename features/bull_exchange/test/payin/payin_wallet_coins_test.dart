import 'dart:io';

import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show testWallet;

import '../../../../test/core_test/wallet/support/sync_spend_fixture.dart';
import '../../../../test/core_test/wallet/support/wallet_model.dart';

class _Inventory extends Mock implements WalletInventory {}

// Published BIP84 account xpub, with no private fixture material.
const _xpub =
    'tpubDC8msFGeGuwnKG9Upg7DM2b4DaRqg3CUZa5g8v2SRQ6K4NSkxUgd7HsL2XVWbVm39y'
    'BA4LAxysQAm397zwQSQoQgewGiYZqrA9DsP4zbQ1M';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const model = PublicBdkWalletModel(
    id: 'payin-coins:regtest',
    network: BitcoinNetwork.regtest,
    externalDescriptor: 'wpkh($_xpub/0/*)',
    internalDescriptor: 'wpkh($_xpub/1/*)',
  );

  for (final mode in ['ready', 'closed', 'unknown policy']) {
    test('payin distinguishes a known empty partition from $mode', () async {
      final directory = await Directory.systemTemp.createTemp('payin-coins-');
      addTearDown(() => directory.delete(recursive: true));
      final fixture = await SyncSpendFixture.open(directory.path, model);
      addTearDown(fixture.close);
      final inventory = _Inventory();
      when(() => inventory.readWallet(model.id)).thenAnswer(
        (_) async => Ok(
          walletRegistrationForTesting(
            id: model.id,
            network: model.network,
            signer: WalletSigner.local,
          ),
        ),
      );
      final wallet = await fixture.wallet(model.id);
      expect(wallet.snapshot, isNull);
      if (mode == 'closed') await fixture.close();
      final candidates = await walletCoinsOf(
        inventory,
        mode == 'unknown policy'
            ? (key) async => Ok(
                await testWallet(
                  key: key,
                  freezeFailure: const SyncStorageFailure(),
                ),
              )
            : fixture.runtime.loadWallet,
      )(model.id);
      switch (mode) {
        case 'ready':
          expect(candidates, isEmpty);
          expect(wallet.snapshot?.coins, isNotNull);
        case 'closed':
          expect(candidates, isNull);
          expect(wallet.snapshot, isNull);
        default:
          expect(candidates, isNull);
          expect(wallet.snapshot, isNull);
      }
    });
  }
}
