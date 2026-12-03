import 'initialization_result.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:bb_mobile/init.dart';
import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:bip85_entropy/bip85_entropy.dart';
import 'package:rust_bindings/bwk.dart' as bwk;
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:convert/convert.dart' as convert;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

import '../packages/secrets/test/fixtures/liquid_signing_fixture.dart';
import '../features/recoverbull/test/support/inventory.dart';

import 'package:secrets/testing.dart' show unlockedSessionAuthority;

/// Pins what `secrets` derives, against the FFI the unit suite cannot load.
///
/// Two halves. The first is funds-free and runs anywhere: fixed mnemonics in,
/// fixed keys and descriptors out — so a change in how a key is born fails
/// here instead of moving a user's wallet. The Liquid descriptor is only
/// checkable here at all, since lwk is FFI-bound.
///
/// Offline signatures cover successful Liquid finalization here and successful Bitcoin finalization in the package unit suite. Refusal cases keep storage failures separate and drop library messages.
Future<void> main({bool isInitialized = false}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isInitialized) {
    requireSuccessfulBullInitialization(await Bull.init());
  }

  // The published BIP39 vector for entropy ffff…ff. Public, so no funds and
  // nothing to leak.
  const words = [
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'zoo',
    'wrong',
  ];

  late Secrets secrets;
  late Directory scratch;
  final imported = <String, Secret>{};

  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('secrets_vectors_');
    secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => scratch.path,
    );
  });

  tearDownAll(() async {
    if (scratch.existsSync()) await scratch.delete(recursive: true);
  });

  T unwrap<T>(Result<T, SecretFailure> r) => switch (r) {
    Ok(:final value) => value,
    Err(:final failure) => fail('failed: ${failure.runtimeType}'),
  };

  Future<Secret> importFixture(
    List<String> words, {
    String? passphrase,
  }) async => switch (await secrets.import(
    words: words,
    passphrase: passphrase,
    language: Language.english,
  )) {
    Ok(:final value) => value,
    Err(failure: SecretAlreadyExistsFailure(:final id)) => unwrap(
      await secrets.fetch(id),
    ),
    Err(:final failure) => fail('import: ${failure.runtimeType}'),
  };

  Future<Secret> importWords({String? passphrase}) async {
    final key = passphrase ?? '';
    return imported[key] ??= await importFixture(words, passphrase: passphrase);
  }

  group('derivation is pinned, so a key cannot be reborn by accident', () {
    // The fingerprints and keys below are the same constants
    // `packages/secrets/test/fingerprint_vectors_test.dart` pins in pure Dart;
    // here they are asserted against bdk and lwk. `3f635a63` was computed
    // independently by a second auditor before being pinned.
    const zooId = '3f635a63';
    const zooZpub =
        'zpub6rD5AGSXPTDMSnpmczjENMT3NvVF7q5MySww6uxitUsBYgkZLeBywrcwUWhW5YkeY2aS7xc45APPgfA6s6wWfG2gnfABq6TDz9zqeMu2JCY';
    const zooVpub =
        'vpub5YePEeNjBvnC6tZF84CnP5tFTVEGSA9tdCunoueAReLc7AfmynBGnQdcwUmfoyyFyucAXxTMc4S895n71NVC3VsaTWQbahtw6MH4iUD56xJ';
    // The descriptor carries the account key in standard encoding — tpub on
    // test networks — whatever prefix the xpub is *displayed* with.
    const zooTpub =
        'tpubDCgYNDYFCZpc5H8LExm81BQd8YcpJndx14YXjFV5XZrFxexwZKMVAycjDvmdLJELb6NgeVAM4UyGbqVqqdATXQh5FnYkS4C9DkzmFc9A86Z';
    const zooBip85At0 =
        'c8e13c54dfebea496b2f3bcde9d92fc548119ec977037ba200294b7be6ac83d3';

    test('the fingerprint is the master fingerprint of these words', () async {
      final secret = await importWords();
      expect(secret.id.hex, zooId);
    });

    test('account-one descriptors carry the selected testnet xpub', () async {
      final secret = await importWords();
      final xpub = unwrap(
        await secret.derive.xpub(
          network: BitcoinNetwork.testnet,
          scriptType: ScriptType.bip84,
          accountIndex: 1,
        ),
      );
      final descriptors = unwrap(
        await secret.derive.descriptors.bitcoin(
          network: BitcoinNetwork.testnet,
          scriptType: ScriptType.bip84,
          accountIndex: 1,
        ),
      );
      final canonicalKey = XpubType.tpub.reencode(xpub);
      expect(xpub, isNot(zooVpub));
      expect(
        descriptors.external,
        startsWith("wpkh([$zooId/84'/1'/1']$canonicalKey/0/*)"),
      );
      expect(
        descriptors.internal,
        startsWith("wpkh([$zooId/84'/1'/1']$canonicalKey/1/*)"),
      );
    });

    test('bip84 xpub, mainnet and testnet', () async {
      final secret = await importWords();

      expect(
        unwrap(
          await secret.derive.xpub(
            network: BitcoinNetwork.mainnet,
            scriptType: ScriptType.bip84,
          ),
        ),
        zooZpub,
      );
      expect(
        unwrap(
          await secret.derive.xpub(
            network: BitcoinNetwork.testnet,
            scriptType: ScriptType.bip84,
          ),
        ),
        zooVpub,
      );
    });

    test('the public descriptors carry no private key', () async {
      final secret = await importWords();

      final descriptors = unwrap(
        await secret.derive.descriptors.bitcoin(
          network: BitcoinNetwork.testnet,
          scriptType: ScriptType.bip84,
        ),
      );

      // Pinned up to the checksum, which only bdk can compute: origin, path
      // and the account key are the whole of what a descriptor says.
      expect(
        descriptors.external,
        startsWith("wpkh([$zooId/84'/1'/0']$zooTpub/0/*)"),
      );
      expect(
        descriptors.internal,
        startsWith("wpkh([$zooId/84'/1'/0']$zooTpub/1/*)"),
      );
      for (final d in [descriptors.external, descriptors.internal]) {
        expect(d, isNot(contains('tprv')));
        expect(d, isNot(contains('xprv')));
        for (final word in {...words}) {
          expect(d, isNot(contains(word)));
        }
      }
    });

    test('Liquid regtest is derived, not refused', () async {
      // lwk-dart expresses Liquid regtest since #99. A confidential
      // descriptor carries no network (testnet and regtest share coin type 1'
      // and the tpub encoding); the chain shows in the addresses the wallet
      // derives, which lwk builds for the network it is given.
      final secret = await importWords();
      final regtest = unwrap(
        await secret.derive.descriptors.liquid(network: LiquidNetwork.regtest),
      );
      expect(regtest, contains('ct('));
      expect(regtest, contains(secret.id.hex));
    });

    test('the Liquid descriptor equals lwk-dart\'s golden vectors', () async {
      // Copied from lwk-dart's `keys_and_addresses_derive_as_before` (pinned
      // through bull_sdk; produced with lwk 0.18.1 and LWK master alike) for
      // the published BIP39 vector "abandon … about", plus its independent
      // passphrase and Japanese vectors. Unit tests cannot load lwk, so this
      // is where the app pins its own Liquid keys.
      const abandon = [
        'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'abandon', //
        'abandon', 'abandon', 'abandon', 'abandon', 'abandon', 'about',
      ];
      const japanese = [
        'あいこくしん', 'あいこくしん', 'あいこくしん', 'あいこくしん', //
        'あいこくしん', 'あいこくしん', 'あいこくしん', 'あいこくしん', //
        'あいこくしん', 'あいこくしん', 'あいこくしん', 'あおぞら',
      ];
      Future<String> liquid(Secret secret, LiquidNetwork network) async =>
          unwrap(await secret.derive.descriptors.liquid(network: network));

      final plain = await importFixture(abandon);
      expect(plain.id.hex, '73c5da0a');
      expect(
        await liquid(plain, LiquidNetwork.mainnet),
        'ct(slip77(9c8e4f05c7711a98c838be228bcb84924d4570ca53f35fa1c793e58841d47023),elwpkh([73c5da0a/84h/1776h/0h]xpub6CRFzUgHFDaiDAQFNX7VeV9JNPDRabq6NYSpzVZ8zW8ANUCiDdenkb1gBoEZuXNZb3wPc1SVcDXgD2ww5UBtTb8s8ArAbTkoRQ8qn34KgcY/<0;1>/*))#y8jljyxl',
      );
      expect(
        await liquid(plain, LiquidNetwork.testnet),
        'ct(slip77(9c8e4f05c7711a98c838be228bcb84924d4570ca53f35fa1c793e58841d47023),elwpkh([73c5da0a/84h/1h/0h]tpubDC8msFGeGuwnKG9Upg7DM2b4DaRqg3CUZa5g8v2SRQ6K4NSkxUgd7HsL2XVWbVm39yBA4LAxysQAm397zwQSQoQgewGiYZqrA9DsP4zbQ1M/<0;1>/*))#xte2lx9x',
      );
      expect(
        await liquid(
          await importFixture(abandon, passphrase: 'TREZOR'),
          LiquidNetwork.mainnet,
        ),
        'ct(slip77(e974a8dfcbd463d5d7f934fa35916ab1edd15ad5b4d1a9dde4bd89eec0bcc872),elwpkh([b4e3f5ed/84h/1776h/0h]xpub6CzUJ282mBSqDR69LkEEFWr11oY6gcy47Mt6Hfoeb2Tgzq8AN6asRYv9LjwC6f9a6pDqswqHdtnJmuniNqDP7ZgBoPqy55az9tGUHk4KPoc/<0;1>/*))#xvqkzrvl',
      );
      final fromJapanese = switch (await secrets.import(
        words: japanese,
        language: Language.japanese,
        passphrase: '㍍ガバヴァぱばぐゞちぢ十人十色',
      )) {
        Ok(:final value) => value,
        Err(failure: SecretAlreadyExistsFailure(:final id)) => unwrap(
          await secrets.fetch(id),
        ),
        Err(:final failure) => fail('import: ${failure.runtimeType}'),
      };
      expect(
        await liquid(fromJapanese, LiquidNetwork.mainnet),
        'ct(slip77(45ca5d9811bccd804a5b51aaf262a6b5be46f0fee838fcc5d1451b3c23944f54),elwpkh([d9a4c6ac/84h/1776h/0h]xpub6CxzR79MsXkn6uYBAQXiFxPxHLCTkLSgjfi2GrYkAo2NgUY3KCh3a6tgMnJMNV7ZdUvpLV2Dsp4nB5t3rFhNbGExFBb5euGVcqhKZkPx9PF/<0;1>/*))#2q0d70qc',
      );
    });

    test('the Liquid descriptor honours the passphrase', () async {
      // Liquid derives from the secret's full BIP39 seed, as Bitcoin does. An
      // empty passphrase keeps every existing (passphrase-less) wallet's
      // descriptor; a passphrase gives another wallet. Checkable only here,
      // since lwk needs the FFI.
      final plain = await importWords();
      final withPassphrase = await importWords(passphrase: 'TREZOR');
      expect(withPassphrase.id.hex, isNot(plain.id.hex));

      final a = unwrap(
        await plain.derive.descriptors.liquid(network: LiquidNetwork.testnet),
      );
      final b = unwrap(
        await withPassphrase.derive.descriptors.liquid(
          network: LiquidNetwork.testnet,
        ),
      );

      expect(a, contains('ct('));
      expect(a, contains(plain.id.hex));
      expect(b, isNot(a), reason: 'the passphrase selects another wallet');
      expect(b, contains(withPassphrase.id.hex));
    });

    test('a BIP85 child is the pinned value', () async {
      final secret = await importWords();

      expect(
        unwrap(await secret.derive.bip85.hex(numBytes: 32, index: 0)),
        zooBip85At0,
      );
      expect(
        unwrap(await secret.derive.bip85.hex(numBytes: 32, index: 1)),
        isNot(zooBip85At0),
      );
    });

    test(
      'a Unicode passphrase selects the published seed across consumers',
      () async {
        // Published bip32JP BIP39 vector. The two passphrases differ as strings
        // but have the same NFKD form, including the compatibility character.
        const composed = '㍍ガバヴァぱばぐゞちぢ十人十色';
        const decomposed = 'メートルガバヴァぱばぐゞちぢ十人十色';
        final japanese = [...List.filled(11, 'あいこくしん'), 'あおぞら'];
        const seedHex =
            'a262d6fb6122ecf45be09c50492b31f92e9beb7d9a845987a02cefda57a15f9c'
            '467a17872029a9e92299b5cbdf306e3a0ee620245cbd508959b6cb7ca637bd55';
        final root = Bip32Keys.fromSeed(
          Uint8List.fromList(convert.hex.decode(seedHex)),
        );
        final secret = switch (await secrets.import(
          words: japanese,
          language: Language.japanese,
          passphrase: composed,
        )) {
          Ok(:final value) => value,
          Err(failure: SecretAlreadyExistsFailure(:final id)) => unwrap(
            await secrets.fetch(id),
          ),
          Err(:final failure) => fail('import: ${failure.runtimeType}'),
        };
        expect(unwrap(await secret.verify.seed(seedHex)), isTrue);

        Future<String> preview(String passphrase) async =>
            unwrap(
              await secrets.preview.bitcoinDescriptors(
                words: japanese,
                language: Language.japanese,
                passphrase: passphrase,
                network: BitcoinNetwork.mainnet,
                scriptTypes: {ScriptType.bip84},
              ),
            )[ScriptType.bip84]?.external ??
            (throw StateError('BIP84 preview missing'));
        final bdk = unwrap(
          await secret.derive.descriptors.bitcoin(
            network: BitcoinNetwork.mainnet,
            scriptType: ScriptType.bip84,
          ),
        );
        final accountXpub = root.derivePath("m/84'/0'/0'").neutered.toBase58();
        expect(bdk.external, contains(accountXpub));
        expect(await preview(composed), bdk.external);
        expect(await preview(decomposed), bdk.external);

        final liquid = unwrap(
          await secret.derive.descriptors.liquid(
            network: LiquidNetwork.mainnet,
          ),
        );
        expect(
          liquid,
          'ct(slip77(45ca5d9811bccd804a5b51aaf262a6b5be46f0fee838fcc5d1451b3c23944f54),elwpkh([d9a4c6ac/84h/1776h/0h]xpub6CxzR79MsXkn6uYBAQXiFxPxHLCTkLSgjfi2GrYkAo2NgUY3KCh3a6tgMnJMNV7ZdUvpLV2Dsp4nB5t3rFhNbGExFBb5euGVcqhKZkPx9PF/<0;1>/*))#2q0d70qc',
        );

        List<String> referenceChild(int index) => Bip85Entropy.deriveMnemonic(
          xprvBase58: root.toBase58(),
          language: bip39.Language.english,
          length: bip39.MnemonicLength.words12,
          index: index,
        ).words;
        final ark = unwrap(
          await secret.derive.bip85.mnemonic(
            wordCount: MnemonicLength.words12,
            index: 11811,
            language: Language.english,
          ),
        );
        expect(ark, referenceChild(11811));
        final swap = unwrap(
          await secret.derive.swapKey(network: BitcoinNetwork.mainnet),
        );
        expect(swap.mnemonic, referenceChild(26589).join(' '));

        // Compare the account opened by secrets with bwk's stateless BIP352
        // derivation from the published seed. No scan or server is started.
        final expectedSpAddress = await bwk.deriveSpAddressFromSeed(
          seed: convert.hex.decode(seedHex),
          network: bwk.SpNetwork.signet,
        );
        expect(
          unwrap(
            await secret.silentPayments.publicAddress(
              network: bwk.SpNetwork.signet,
            ),
          ),
          expectedSpAddress,
        );
        final account = unwrap(
          await secret.silentPayments.account(
            name: 'unicode-vector',
            network: bwk.SpNetwork.signet,
            blindbitUrl: 'http://127.0.0.1:1',
            electrumUrl: '',
            dataDir: scratch.path,
            dustLimit: BigInt.zero,
            fetchConcurrencyFactor: 1,
            matchConcurrencyFactor: 1,
          ),
        );
        try {
          expect(account.spAddress(), expectedSpAddress);
        } finally {
          await account.dispose();
          await account.release();
        }
      },
    );

    test(
      'the swap key is a BIP85 child of the wallet, never its own key',
      () async {
        // boltz-client 0.4.1 derives the swap mnemonic as the 12-word BIP85
        // child 26589 of the wallet root; the package's own BIP85 is the
        // oracle, pinned against boltz's published vector in
        // packages/secrets/test/swap_key_vector_test.dart. So what swapKey
        // hands out is that child and its keys — not the words this secret
        // stores, and not a key under this secret's fingerprint.
        final secret = await importWords();
        for (final network in [
          BitcoinNetwork.mainnet,
          BitcoinNetwork.testnet,
        ]) {
          final key = unwrap(await secret.derive.swapKey(network: network));
          final child = unwrap(
            await secret.derive.bip85.mnemonic(
              wordCount: MnemonicLength.words12,
              index: 26589,
              language: Language.english,
            ),
          );

          expect(key.mnemonic, child.join(' '), reason: network.name);
          expect(key.mnemonic, isNot(words.join(' ')), reason: network.name);
          expect(key.fingerprint, isNot(secret.id), reason: network.name);
          expect(
            key.xpub,
            isNot(
              unwrap(
                await secret.derive.xpub(
                  network: network,
                  scriptType: ScriptType.bip84,
                ),
              ),
            ),
            reason: network.name,
          );
        }
      },
    );

    test('the swap key includes the passphrase', () async {
      // Decision of 2026-09-15: `walletPassphrase` is sent, so words alone no
      // longer determine the swap key.
      final plain = await importWords();
      final withPassphrase = await importWords(passphrase: 'TREZOR');

      final a = unwrap(
        await plain.derive.swapKey(network: BitcoinNetwork.testnet),
      );
      final b = unwrap(
        await withPassphrase.derive.swapKey(network: BitcoinNetwork.testnet),
      );

      expect(b.fingerprint, isNot(a.fingerprint));
      expect(b.xprv, isNot(a.xprv));
    });

    test(
      'the same entropy in French gets its own Liquid wallet and swap key',
      () async {
        // Entropy 00…00 in both wordlists: one entropy, two BIP39 seeds,
        // since the seed is PBKDF2 over the sentence. Liquid and Boltz derive
        // from that seed, so the French secret must get wallets of its own,
        // not the English sibling's and not a refusal.
        Future<Secret> importIn(List<String> words, Language language) async =>
            switch (await secrets.import(words: words, language: language)) {
              Ok(:final value) => value,
              Err(failure: SecretAlreadyExistsFailure(:final id)) => unwrap(
                await secrets.fetch(id),
              ),
              Err(:final failure) => fail('import: ${failure.runtimeType}'),
            };
        final english = await importIn([
          ...List.filled(11, 'abandon'),
          'about',
        ], Language.english);
        final french = await importIn([
          ...List.filled(11, 'abaisser'),
          'abeille',
        ], Language.french);
        expect(french.id.hex, isNot(english.id.hex));

        final englishLiquid = unwrap(
          await english.derive.descriptors.liquid(
            network: LiquidNetwork.mainnet,
          ),
        );
        final frenchLiquid = unwrap(
          await french.derive.descriptors.liquid(
            network: LiquidNetwork.mainnet,
          ),
        );
        expect(frenchLiquid, isNot(englishLiquid));
        // The key origin is the master fingerprint of the seed it came from,
        // which Dart computes independently of lwk.
        expect(frenchLiquid, contains(french.id.hex));
        expect(englishLiquid, contains(english.id.hex));

        for (final secret in [english, french]) {
          final key = unwrap(
            await secret.derive.swapKey(network: BitcoinNetwork.mainnet),
          );
          final child = unwrap(
            await secret.derive.bip85.mnemonic(
              wordCount: MnemonicLength.words12,
              index: 26589,
              language: Language.english,
            ),
          );
          expect(key.mnemonic, child.join(' '));
        }
      },
    );

    test(
      'a vault restores its words with a separately supplied passphrase',
      () async {
        final withPassphrase = await importWords(passphrase: 'TREZOR');
        final fixture = await VaultInventoryFixture.open(parent: scratch);
        await fixture.add(withPassphrase.id);
        final scopedSecrets = Secrets(
          authority: fixture.authority,
          scratchDirectory: () async => scratch.path,
        );
        final member = unwrap(await scopedSecrets.fetch(withPassphrase.id));
        final sealed = unwrap(
          await fixture.inventory.createRecoverbullBackup(secret: member),
        );

        // Missing passphrase is refused before import. Only an explicit
        // unverified request may open the empty-passphrase sibling.
        final missing = await secrets.recoverbull.restore(
          vault: sealed.vault,
          key: sealed.key,
        );
        expect(
          (missing as Err<RestoredVault, SecretFailure>).failure,
          isA<VaultIdentityMismatchFailure>(),
        );
        final bare = unwrap(
          await secrets.recoverbull.restore(
            vault: sealed.vault,
            key: sealed.key,
            allowUnverified: true,
          ),
        );
        expect(bare.secret.id.hex, zooId);

        final whole = unwrap(
          await secrets.recoverbull.restore(
            vault: sealed.vault,
            key: sealed.key,
            passphrase: 'TREZOR',
          ),
        );
        expect(whole.secret.id.hex, withPassphrase.id.hex);
      },
    );
  });

  test(
    'signs and finalizes the upstream Liquid fixture without chain access',
    () async {
      final secret = await importFixture([
        ...List.filled(11, 'abandon'),
        'about',
      ]);
      final unsigned = lwk.LiquidTransaction.fromPset(
        psetString: liquidSigningPset,
      );
      final before = scratch.listSync().length;
      final String expectedTxid;
      try {
        expect(unsigned.getInputs().single.witness, isEmpty);
        expectedTxid = unsigned.txid();
      } finally {
        unsigned.dispose();
      }

      final signed = unwrap(
        await secret.sign.pset(
          liquidSigningPset,
          network: LiquidNetwork.testnet,
        ),
      );
      final transaction = lwk.LiquidTransaction.fromPset(psetString: signed);
      try {
        final witness = transaction.getInputs().single.witness;
        expect(witness, hasLength(2));
        expect(witness.first, startsWith('30'), reason: 'DER-encoded ECDSA');
        expect(witness.first, endsWith('01'), reason: 'SIGHASH_ALL');
        expect(witness.last, liquidSigningPublicKey);
        expect(transaction.txid(), expectedTxid);
        expect(transaction.outputCount(), BigInt.from(3));
        expect(scratch.listSync().length, before);
      } finally {
        transaction.dispose();
      }
    },
  );

  group('a refused signature is classified where it happened', () {
    // Only checkable with the FFI loaded: both refusals come out of bdk and
    // lwk. What they must not be is a `FetchSecretFailure` — that reads as
    // "your seed is unreadable" — and what they must not carry is the
    // library's own message, which quotes its input.
    test('a PSBT that does not parse is a use failure', () async {
      final secret = await importWords();

      final result = await secret.sign.psbt(
        'not a psbt',
        network: BitcoinNetwork.testnet,
        scriptType: ScriptType.bip84,
      );

      final failure = switch (result) {
        Err(:final failure) => failure,
        Ok() => fail('a non-PSBT was accepted'),
      };
      expect(failure, isA<UseSecretFailure>());
      expect(failure.logMessage, isNotNull);
      expect(failure.logMessage, isNot(contains('not a psbt')));
    });

    test('a PSET that does not parse carries no lwk message', () async {
      final secret = await importWords();

      final result = await secret.sign.pset(
        'not a pset',
        network: LiquidNetwork.testnet,
      );

      final failure = switch (result) {
        Err(:final failure) => failure,
        Ok() => fail('a non-PSET was accepted'),
      };
      expect(failure, isA<UseSecretFailure>());
      // `logMessage` is the exception's type name and nothing else — asserted
      // positively, so a null here cannot pass as "contains no word".
      expect(failure.logMessage, 'LiquidSigningFailed');
    });

    test('signing leaves no scratch directory behind', () async {
      // lwk has no in-memory persister, so each signature creates a directory
      // under the host's scratch path. A leftover would be a confidential
      // descriptor in an unencrypted file, outside the keystore.
      final secret = await importWords();
      final before = scratch.listSync().length;

      expect(
        await secret.sign.pset('not a pset', network: LiquidNetwork.testnet),
        isA<Err<String, SecretFailure>>(),
      );

      expect(scratch.listSync().length, before);
    });
  });
}
