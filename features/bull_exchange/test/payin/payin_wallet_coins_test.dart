import 'dart:async';
import 'dart:io';

import 'package:bull_exchange/src/payin/payin_spend_calls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/protocol.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show testWallet;

import '../../../../packages/sync/test/support/native_funding.dart';
import '../../../../test/core_test/wallet/support/sync_spend_fixture.dart';
import '../../../../test/core_test/wallet/support/wallet_model.dart';

class _Inventory extends Mock implements WalletInventory {}

// Published BIP84 account xpub, with no private fixture material.
const _xpub =
    'tpubDC8msFGeGuwnKG9Upg7DM2b4DaRqg3CUZa5g8v2SRQ6K4NSkxUgd7HsL2XVWbVm39y'
    'BA4LAxysQAm397zwQSQoQgewGiYZqrA9DsP4zbQ1M';

T _value<T>(Result<T, SyncFailure> result) =>
    result.fold((value) => value, (failure) => fail(failure.logCode));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const model = PublicBdkWalletModel(
    id: 'payin-coins:regtest',
    network: BitcoinNetwork.regtest,
    externalDescriptor: 'wpkh($_xpub/0/*)',
    internalDescriptor: 'wpkh($_xpub/1/*)',
  );

  test(
    'payin reads a published coin while the native writer is held',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'payin-warm-coins-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final fixture = await SyncSpendFixture.open(directory.path, model);
      addTearDown(fixture.close);
      fundBitcoinNativeStore(directory.path, fixture.descriptor);
      final runtime = fixture.runtime;
      final wallet = _value(await runtime.loadWallet(fixture.key));
      final publication =
          wallet.snapshot ?? fail('Expected a warm publication');
      final coin =
          publication.coins?.spendable.single ??
          fail('Expected an unfrozen fixture coin');
      final stamp = _value(await runtime.readRevision(fixture.key)).stamp;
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
      var loads = 0;
      final candidates = walletCoinsOf(
        inventory,
        openWallet: runtime.wallet,
        loadWallet: (key) {
          loads++;
          return runtime.loadWallet(key);
        },
      );

      final entered = Completer<void>();
      final release = Completer<void>();
      final writer = runtime.withRevisionAdmission(fixture.key, (
        current,
      ) async {
        expect(current.revision, stamp);
        entered.complete();
        await release.future;
      });
      try {
        await Future.any([
          entered.future,
          writer.then((_) => fail('Expected an active writer admission')),
        ]);
        expect(wallet.snapshot?.ownsOutpoint(coin.outpoint), isTrue);
        expect(
          await wallet.tx.check(),
          isA<Err<void, SyncFailure>>().having(
            (err) => err.failure,
            'failure',
            isA<SyncBusyFailure>(),
          ),
        );
        expect(_value(await runtime.readRevision(fixture.key)).stamp, stamp);
        final available = await candidates(model.id);
        expect(wallet.snapshot, same(publication));
        expect(release.isCompleted, isFalse);
        expect(available?.map((value) => value.outpoint), [coin.outpoint]);
        expect(loads, 0);
      } finally {
        release.complete();
        _value(await writer);
      }
      expect((await candidates(model.id))?.map((value) => value.outpoint), [
        coin.outpoint,
      ]);
      expect(loads, 0);
    },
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
      final unknown = mode == 'unknown policy'
          ? await testWallet(
              key: fixture.key,
              freezeFailure: const SyncStorageFailure(),
            )
          : null;
      if (unknown != null) {
        expect(unknown.snapshot, isNotNull);
        expect(unknown.snapshot?.coins, isNull);
      }
      var loads = 0;
      final candidates = await walletCoinsOf(
        inventory,
        openWallet: (key) async =>
            unknown == null ? await fixture.runtime.wallet(key) : Ok(unknown),
        loadWallet: (key) async {
          loads++;
          return unknown == null
              ? await fixture.runtime.loadWallet(key)
              : Ok(unknown);
        },
      )(model.id);
      switch (mode) {
        case 'ready':
          expect(loads, 1);
          expect(candidates, isEmpty);
          expect(wallet.snapshot?.coins, isNotNull);
        case 'closed':
          expect(loads, 0);
          expect(candidates, isNull);
          expect(wallet.snapshot, isNull);
        default:
          expect(loads, 1);
          expect(candidates, isNull);
          expect(unknown?.snapshot?.coins, isNull);
      }
    });
  }
}
