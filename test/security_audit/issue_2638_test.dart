// Security audit reproducer for https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2638
// Finding: unsupported SeedSigner static and Specter xpub scans fail silently —
// the catch block only logs and resets, with no user-visible error.
// Regression test for the fix. The scan screen is intentionally out of scope;
// it must map the parser failure to a visible error separately.

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:signers/signers.dart';
import 'package:wallet_import/wallet_import.dart';

void main() {
  group('Security audit #2638 watch-only scan', () {
    const xpub =
        'xpub6DJwRncrB8eNrzUq8XxgjwCZsEeWP8FeqBJbJQZ8JfuDwLdAzyjhHiHJieNuar1wjQTyihhMWtaKGE4DUd8uBgtyrNJqF5drwbNVUqb83b7';
    const originPrefixedXpub = '[86241f88/84h/0h/0h]$xpub';

    test('parser accepts origin-prefixed xpub input as a descriptor and maps unsupported formats', () async {
      final parsed = await WatchOnlyInput.parse(
        originPrefixedXpub,
        signerDevice: SignerDevice.specter,
      );
      final input = (parsed as Ok<WatchOnlyInput, ImportFailure>).value;
      expect(input, isA<WatchOnlyDescriptorInput>());
      final descriptorInput = input as WatchOnlyDescriptorInput;
      expect(descriptorInput.keyOrigin, '[86241f88/84h/0h/0h]');
      expect(descriptorInput.signerDevice, SignerDevice.specter);
      expect(descriptorInput.scriptType, ScriptType.bip84);

      for (final unsupportedInput in [
        '[86241f88/86h/0h/0h]$xpub',
        '[86241f88/48h/0h/0h/2h]$xpub',
        'p1of2 [86241f88/84h/0h/0h]$xpub',
      ]) {
        final unsupported = await WatchOnlyInput.parse(
          unsupportedInput,
          signerDevice: SignerDevice.specter,
        );
        expect(
          (unsupported as Err<WatchOnlyInput, ImportFailure>).failure,
          isA<InvalidWatchOnlyInputFailure>(),
        );
      }
    });
  });
}
