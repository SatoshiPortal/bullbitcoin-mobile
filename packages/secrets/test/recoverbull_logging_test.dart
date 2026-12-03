import 'package:primitives/primitives.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/secrets.dart';

import 'support/open_inventory.dart';

void main() {
  test(
    'backup and restore diagnostics contain no identity or derivation path',
    () async {
      final directory = await vaultTestDirectory('vault-logging-');
      final opened = await openFreshInventory(directory);
      addTearDown(() async {
        await opened.inventory.close();
        await opened.admission.close();
        await directory.delete(recursive: true);
      });
      final secrets = Secrets(
        authority: opened.authority,
        scratchDirectory: () async => '.',
      );
      final secret = (await secrets.import(
        words: '${'abandon ' * 11}about'.split(' '),
        language: Language.english,
      ) as Ok<Secret, SecretFailure>).value;
      valueOf(
        await opened.inventory.registerWallet(
          localWallet('one', secret.id.hex),
        ),
      );
      final messages = <String>[];
      final previous = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) messages.add(message);
      };
      try {
        final backup = (await opened.inventory.createRecoverbullBackup(
          secret: secret,
        ) as Ok<({EncryptedVault vault, VaultKey key}), SecretFailure>).value;
        expect(
          await secrets.recoverbull.restore(
            vault: backup.vault,
            key: backup.key,
          ),
          isA<Ok>(),
        );
        await Future<void>.delayed(Duration.zero);
        expect(messages, isNotEmpty);
        expect(messages.join('\n'), isNot(contains(secret.id.hex)));
        expect(messages.join('\n'), isNot(contains("1608'/")));
      } finally {
        debugPrint = previous;
      }
    },
  );
}
