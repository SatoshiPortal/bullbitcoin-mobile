import 'package:rust_bindings/bwk.dart' as bwk;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_secret_usecase.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';

import '../../../../../packages/secrets/test/support/open_inventory.dart';

void main() {
  for (final language in bip39.Language.values) {
    for (final passphrase in ['', 'TREZOR']) {
      for (final network in [
        BitcoinNetwork.mainnet,
        BitcoinNetwork.testnet,
        BitcoinNetwork.regtest,
      ]) {
        test(
          '${language.name} with passphrase ${passphrase.isNotEmpty} uses the $network default',
          () async {
            FakeSecureStoragePlatform().install();
            final secrets = Secrets(
              authority: unlockedSessionAuthority(),
              scratchDirectory: () async => '/tmp',
            );
            final words = bip39.Mnemonic(List.filled(16, 0), language).words;
            final imported = await secrets.import(
              words: words,
              language: language,
              passphrase: passphrase,
            );
            final secret = (imported as Ok<Secret, SecretFailure>).value;
            final result = await GetSpSecretUsecase(
              readDefaultFingerprint: (requested) async {
                expect(requested, network);
                return Ok(secret.id);
              },
              secrets: secrets,
            ).execute(network);

            expect(result, isA<Ok<Secret, SilentFailure>>());
            expect(
              (result as Ok<Secret, SilentFailure>).value.info.id,
              secret.info.id,
            );
          },
        );
      }
    }
  }

  test('Signet is rejected before looking up wallets', () async {
    FakeSecureStoragePlatform().install();
    final secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '/tmp',
    );

    final result = await GetSpSecretUsecase(
      readDefaultFingerprint: (_) => throw StateError('inventory called'),
      secrets: secrets,
    ).execute(BitcoinNetwork.signet);

    expect(result, isA<Err<Secret, SilentFailure>>());
    expect(
      (result as Err<Secret, SilentFailure>).failure,
      isA<SilentUnsupportedNetwork>(),
    );
  });

  group('Regtest custody binding with the real catalogue and BWK', () {
    setUpAll(BullSdk.init);
    tearDownAll(BullSdk.dispose);

    test(
      'only an authorized local Regtest default can open and reopen SP',
      () async {
        final directory = await vaultTestDirectory('silent-regtest-inventory-');
        addTearDown(() => directory.delete(recursive: true));
        final opened = await openFreshInventory(directory);
        final inventory = opened.inventory;
        addTearDown(() async {
          await inventory.close();
          await opened.admission.close();
        });
        final secrets = Secrets(
          authority: opened.authority,
          scratchDirectory: () async => directory.path,
        );
        const network = BitcoinNetwork.regtest;
        const nativeNetwork = bwk.SpNetwork.regtest;
        // The public BIP39 all-ones entropy vector, used only for Regtest here.
        final local = valueOf(
          await secrets.import(
            words: bip39.Mnemonic(
              List.filled(16, 255),
              bip39.Language.english,
            ).words,
            language: Language.english,
          ),
        );
        final fingerprint = local.id.hex;
        final lookup = readSilentDefaultFromInventory(inventory);
        final usecase = GetSpSecretUsecase(
          readDefaultFingerprint: lookup,
          secrets: secrets,
        );

        // A Testnet public default is visible, not a fallback or a seed source.
        valueOf(
          await inventory.registerWallet(
            watchOnlyWallet('wpkh([01234567/84h/1h/0h])', isDefault: true),
          ),
        );
        expect(
          valueOf(await lookup(BitcoinNetwork.testnet)),
          Fingerprint('01234567'),
        );
        expect(valueOf(await lookup(network)), isNull);
        expect(
          await usecase.execute(network),
          isA<Err<Secret, SilentFailure>>(),
        );

        Future<RegisteredWallet> registration({required bool watchOnly}) async {
          final accountIndex = watchOnly ? 1 : 0;
          final descriptors = valueOf(
            await local.derive.descriptors.bitcoin(
              network: network,
              scriptType: ScriptType.bip84,
              accountIndex: accountIndex,
            ),
          );
          final publicKey = valueOf(
            await local.derive.xpub(
              network: network,
              scriptType: ScriptType.bip84,
              accountIndex: accountIndex,
            ),
          );
          return RegisteredWallet(
            id: 'wpkh([$fingerprint/84h/1h/${accountIndex}h]):regtest',
            secretFingerprint: watchOnly ? null : fingerprint,
            masterFingerprint: fingerprint,
            signer: watchOnly ? 'none' : 'local',
            network: 'bitcoinRegtest',
            xpub: publicKey,
            externalDescriptor: descriptors.external,
            internalDescriptor: descriptors.internal,
            isDefault: true,
            label: null,
            birthday: null,
          );
        }

        final watchOnly = await registration(watchOnly: true);
        valueOf(await inventory.registerWallet(watchOnly));
        expect(valueOf(await lookup(network)), isNull);
        expect(
          await usecase.execute(network),
          isA<Err<Secret, SilentFailure>>(),
        );
        valueOf(await inventory.removeWallet(watchOnly.id));

        valueOf(
          await inventory.registerWallet(await registration(watchOnly: false)),
        );
        expect(valueOf(await lookup(network)), local.id);
        final initial = valueOf(await usecase.execute(network));
        expect(initial.id, local.id);
        final expected = valueOf(
          await initial.silentPayments.publicAddress(network: nativeNetwork),
        );
        expect(expected.startsWith('sprt1'), isTrue);

        // Same open-from-secret capability as Silent, without its online
        // Electrum listener, a scan, or any transaction operation.
        Future<void> openAndClose(Secret secret) async {
          final account = valueOf(
            await secret.silentPayments.account(
              name: 'regtest-fixture',
              network: nativeNetwork,
              blindbitUrl: 'http://127.0.0.1:1',
              electrumUrl: '',
              dataDir: '${directory.path}/sp',
              dustLimit: BigInt.zero,
              fetchConcurrencyFactor: 1,
              matchConcurrencyFactor: 1,
            ),
          );
          try {
            expect(account.spAddress() == expected, isTrue);
          } finally {
            await account.dispose();
            await account.release();
          }
        }

        await openAndClose(initial);
        valueOf(await inventory.registerWallet(watchOnly));
        expect(await lookup(network), isA<Err<Fingerprint?, Failure>>());
        expect(
          await usecase.execute(network),
          isA<Err<Secret, SilentFailure>>(),
        );
        valueOf(await inventory.removeWallet(watchOnly.id));

        expect(await inventory.lock(), isTrue);
        expect(await lookup(network), isA<Err<Fingerprint?, Failure>>());
        expect(
          await usecase.execute(network),
          isA<Err<Secret, SilentFailure>>(),
        );
        valueOf(await inventory.resumeUnprotected());
        final reopened = valueOf(await usecase.execute(network));
        expect(reopened.id, local.id);
        await openAndClose(reopened);
      },
    );
  });
}
