import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:satoshifier/satoshifier.dart' show WatchOnlyDescriptorExtension;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/domain/watch_only/watch_only_wallet_entity.dart';
import 'package:wallet_import/wallet_import.dart';
import 'package:primitives/primitives.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WatchOnlyInput.parse', () {
    const descriptor =
        'wpkh([86241f88/84h/0h/0h]xpub6DJwRncrB8eNrzUq8XxgjwCZsEeWP8FeqBJbJQZ8JfuDwLdAzyjhHiHJieNuar1wjQTyihhMWtaKGE4DUd8uBgtyrNJqF5drwbNVUqb83b7/<0;1>/*)#n8txaeah';
    const originPrefixedXpub =
        '[86241f88/84h/0h/0h]xpub6DJwRncrB8eNrzUq8XxgjwCZsEeWP8FeqBJbJQZ8JfuDwLdAzyjhHiHJieNuar1wjQTyihhMWtaKGE4DUd8uBgtyrNJqF5drwbNVUqb83b7';
    const xpub =
        'xpub6DJwRncrB8eNrzUq8XxgjwCZsEeWP8FeqBJbJQZ8JfuDwLdAzyjhHiHJieNuar1wjQTyihhMWtaKGE4DUd8uBgtyrNJqF5drwbNVUqb83b7';
    const zpub =
        'zpub6ro6vd6Cn6apSQsrXVTE8d6UkygMYj1eAoXW9yUwbE2c1sfSQw2sEMyA4gGtxMpHv64NkoJdSYR7aEnJgUNNoQw7QZnys1vZ1qefVwPVc8T';
    const zpubAsXpub =
        'xpub6D8aKHkNUjVrjpVcrmsyiSuUR3PTfV2eLaV4bBhAqDGqug2yuchjzEet2GMixYWT6opmFr7WXDi1ofZBF5YMCwZuftQ8hCHaUPXNiqfJvLs';
    const liquidDescriptor =
        'wpkh([86241f88/84h/1776h/0h]xpub6DJwRncrB8eNrzUq8XxgjwCZsEeWP8FeqBJbJQZ8JfuDwLdAzyjhHiHJieNuar1wjQTyihhMWtaKGE4DUd8uBgtyrNJqF5drwbNVUqb83b7/<0;1>/*)';

    test('attaches signerDevice to descriptor imports', () async {
      final result = await WatchOnlyInput.parse(
        descriptor,
        signerDevice: SignerDevice.coldcardQ,
      );

      final entity = (result as Ok).value;
      expect(entity, isA<WatchOnlyDescriptorInput>());
      expect(
        (entity as WatchOnlyDescriptorInput).signerDevice,
        SignerDevice.coldcardQ,
      );
    });

    test('parses origin-prefixed xpub as a remote signer descriptor', () async {
      final result = await WatchOnlyInput.parse(
        originPrefixedXpub,
        signerDevice: SignerDevice.specter,
      );

      final input = (result as Ok<WatchOnlyInput, ImportFailure>).value;
      expect(input, isA<WatchOnlyDescriptorInput>());
      final descriptorInput = input as WatchOnlyDescriptorInput;
      expect(descriptorInput.signerDevice, SignerDevice.specter);
      expect(descriptorInput.keyOrigin, '[86241f88/84h/0h/0h]');
      expect(descriptorInput.scriptType, ScriptType.bip84);
      expect(descriptorInput.keyNetwork, BitcoinNetwork.mainnet);
      expect(descriptorInput.value.descriptor.fingerprint, '86241f88');
      expect(
        descriptorInput.value.descriptor.external,
        'wpkh([86241f88/84h/0h/0h]$xpub/0/*)',
      );
      expect(
        descriptorInput.value.descriptor.internal,
        'wpkh([86241f88/84h/0h/0h]$xpub/1/*)',
      );
      expect(descriptorInput.value.canGeneratePsbt, isTrue);

      final entity = WatchOnlyWalletEntity.fromInput(descriptorInput);
      expect(entity, isA<WatchOnlyDescriptorEntity>());
      expect(entity.signer, SignerEntity.remote);
      expect(entity.signerDevice, SignerDevice.specter);
    });

    test(
      'parses origin-prefixed xpub with apostrophes as a descriptor',
      () async {
        final result = await WatchOnlyInput.parse(
          "[86241f88/84'/0'/0']$xpub",
          environment: NetworkEnv.mainnet,
        );

        final input = (result as Ok<WatchOnlyInput, ImportFailure>).value;
        expect(input, isA<WatchOnlyDescriptorInput>());
        final descriptorInput = input as WatchOnlyDescriptorInput;
        expect(descriptorInput.scriptType, ScriptType.bip84);
        expect(descriptorInput.value.descriptor.fingerprint, '86241f88');
      },
    );

    test('rejects malformed key origin instead of dropping it', () async {
      final result = await WatchOnlyInput.parse('[not-an-origin]$xpub');

      expect((result as Err).failure, isA<InvalidWatchOnlyInputFailure>());
    });

    test(
      'normalizes origin-prefixed SLIP-132 zpub to a BDK-valid xpub descriptor',
      () async {
        final result = await WatchOnlyInput.parse(
          '[86241f88/84h/0h/0h]$zpub',
          environment: NetworkEnv.mainnet,
          signerDevice: SignerDevice.specter,
        );

        final input = (result as Ok<WatchOnlyInput, ImportFailure>).value;
        expect(input, isA<WatchOnlyDescriptorInput>());
        final descriptorInput = input as WatchOnlyDescriptorInput;
        expect(descriptorInput.pubkey, zpubAsXpub);
        expect(
          descriptorInput.value.descriptor.external,
          'wpkh([86241f88/84h/0h/0h]$zpubAsXpub/0/*)',
        );
        expect(descriptorInput.value.canGeneratePsbt, isTrue);
        expect(
          () => bdk.Descriptor(
            descriptor: descriptorInput.value.descriptor.external,
            networkKind: bdk.NetworkKind.main,
          ),
          returnsNormally,
        );
      },
    );

    test(
      'rejects non-standard origin depth or unhardened components',
      () async {
        final extraDepth = await WatchOnlyInput.parse(
          '[86241f88/84h/0h/0h/0]$xpub',
        );
        expect(
          (extraDepth as Err).failure,
          isA<InvalidWatchOnlyInputFailure>(),
        );

        final unhardenedAccount = await WatchOnlyInput.parse(
          '[86241f88/84h/0h/5]$xpub',
        );
        expect(
          (unhardenedAccount as Err).failure,
          isA<InvalidWatchOnlyInputFailure>(),
        );
      },
    );

    test('retains hardware provenance when an xpub is scanned', () async {
      final result = await WatchOnlyInput.parse(
        xpub,
        signerDevice: SignerDevice.coldcardQ,
      );

      final entity = (result as Ok).value as WatchOnlyXpubInput;
      expect(entity.signerDevice, SignerDevice.coldcardQ);
      expect(entity.captureEnvironment(NetworkEnv.regtest), isA<Err>());
    });

    test('rejects a signet selection', () async {
      final result = await WatchOnlyInput.parse(
        xpub,
        environment: NetworkEnv.signet,
      );
      expect((result as Err).failure, isA<InvalidWatchOnlyInputFailure>());
    });

    test('rejects Liquid descriptors', () async {
      final result = await WatchOnlyInput.parse(liquidDescriptor);
      expect((result as Err).failure, isA<InvalidWatchOnlyInputFailure>());
    });
  });
}
