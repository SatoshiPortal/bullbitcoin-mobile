import 'dart:async';
import 'dart:io';

import 'package:ark/funding.dart';
import 'package:bull_logger/bull_logger.dart' show log;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart' show RegisteredWallet;
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:transactions/testing.dart';

import '../../../../packages/secrets/test/support/open_inventory.dart';
import '../../../../packages/spend/test/public_bitcoin_fixture.dart';

class _Spender extends Mock implements WalletSpender {}

class _SigningReadBarrier extends FakeSecureStoragePlatform {
  final entered = Completer<void>();
  final release = Completer<void>();
  int? remainingReads;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    if (remainingReads case final remaining?) {
      remainingReads = remaining - 1;
      if (remaining == 1) {
        entered.complete();
        await release.future;
      }
    }
    return super.read(key: key, options: options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final duringLoad in [true, false]) {
    test(
      duringLoad
          ? 'receiver catalogue withdrawal during material loading never calls the signer'
          : 'receiver grant withdrawal inside signing returns a typed refusal',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'payjoin-signing-fence-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final opened = await openFreshInventory(directory);
        addTearDown(() async {
          await opened.inventory.close();
          await opened.admission.close();
        });
        final storage = _SigningReadBarrier()..install();
        final secrets = Secrets(
          authority: opened.authority,
          scratchDirectory: () async => directory.path,
        );
        final secret = valueOf(
          await secrets.import(
            words: [...List.filled(11, 'abandon'), 'about'],
            language: Language.english,
          ),
        );
        final key = WalletKey(
          id: 'wpkh([${secret.id.hex}/84h/0h/0h])',
          network: BitcoinNetwork.mainnet,
        );
        final descriptors = valueOf(
          await secret.derive.descriptors.bitcoin(
            network: BitcoinNetwork.mainnet,
            scriptType: ScriptType.bip84,
          ),
        );
        valueOf(
          await opened.inventory.registerWallet(
            RegisteredWallet(
              id: key.id,
              secretFingerprint: secret.id.hex,
              masterFingerprint: secret.id.hex,
              signer: 'local',
              network: 'bitcoinMainnet',
              xpub: '',
              externalDescriptor: descriptors.external,
              internalDescriptor: descriptors.internal,
              label: null,
              birthday: null,
              isDefault: false,
            ),
          ),
        );

        final spender = _Spender();
        final wallet = await testWallet(key: key, spender: spender);
        when(() => spender.annotate(key, wallet.revision, publicBitcoinPsbt))
            .thenAnswer((_) async => const Ok(publicBitcoinPsbt));
        final adapter = PayjoinWalletAdapter(
          secrets,
          (_) async => Ok(wallet),
          opened.inventory,
          const ArkFundingSigningGuard(authority: null),
          const UnrestrictedSigningPolicy(),
          captureOwnership: (_) async => Ok((
            revision: wallet.revision,
            ownership: OwnershipIndex(
              revision: wallet.revision,
              scripts: const [],
              outpoints: const [],
            ),
          )),
          annotatePayjoin: (
            requestedKey,
            psbt, {
            required expectedLifecycle,
            catalogueIsCurrent,
          }) => spender.annotate(requestedKey, expectedLifecycle, psbt),
        );
        final ownership = await adapter.captureOwnership(
          walletId: key.id,
          network: BitcoinNetwork.mainnet,
        );
        final catalogue = opened.inventory.walletCatalogue;
        final stamp = catalogue.capture();
        if (stamp == null) fail('Expected the receiver grant');

        var signatures = 0;
        final signedInNative = Completer<void>();
        Future<bool>? locking;
        final subscription = log.logger.logger.onRecord.listen((event) {
          if (!event.message.contains('Signed PSBT finalized:')) return;
          signatures++;
          if (!duringLoad && !signedInNative.isCompleted) {
            // The native signer emitted this before returning its result.
            locking = opened.inventory.lock();
            signedInNative.complete();
          }
        });
        addTearDown(subscription.cancel);
        if (duringLoad) storage.remainingReads = 2; // Describe, then load.
        final outcome = adapter
            .signPsbt(
              walletId: key.id,
              network: BitcoinNetwork.mainnet,
              psbt: publicBitcoinPsbt,
              witness: ownership.witness,
            )
            .then<Object>((value) => value, onError: (Object error) => error);
        if (duringLoad) {
          try {
            await storage.entered.future.timeout(const Duration(seconds: 5));
            valueOf(await opened.inventory.removeWallet(key.id));
            expect(opened.authority.isCurrent(stamp.grant), isTrue);
            expect(catalogue.isCurrent(stamp), isFalse);
          } finally {
            storage.release.complete();
          }
        } else {
          await signedInNative.future.timeout(const Duration(seconds: 5));
          expect(await locking, isTrue);
          expect(catalogue.isCurrent(stamp), isFalse);
        }
        final result = await outcome;
        expect(signatures, duringLoad ? 0 : 1);
        expect(
          result,
          isA<PayjoinSpendBlockedException>().having(
            (failure) => failure.busy,
            'busy',
            false,
          ),
        );
      },
    );
  }
}
