import 'dart:io';

import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart';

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

  for (final closeBeforeLoad in [false, true]) {
    test(
      closeBeforeLoad
          ? 'payin does not treat a failed cold load as an empty list'
          : 'payin loads a cold wallet before reading candidates',
      () async {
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
        expect(wallet.coins.spendable.now.status, ValueStatus.notLoaded);
        if (closeBeforeLoad) await fixture.close();
        final candidates = await walletCoinsOf(inventory, fixture.runtime)(
          model.id,
        );
        if (closeBeforeLoad) {
          expect(candidates, isNull);
          expect(wallet.coins.spendable.now.status, ValueStatus.closed);
        } else {
          expect(candidates, isEmpty);
          expect(wallet.coins.spendable.now.status, ValueStatus.ready);
        }
      },
    );
  }
}
