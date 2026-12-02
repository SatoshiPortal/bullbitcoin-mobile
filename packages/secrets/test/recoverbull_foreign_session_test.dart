import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

import 'support/open_inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a handle from another authority cannot use the live inventory',
    () async {
      final directory = await vaultTestDirectory('vault-foreign-session-');
      final opened = await openFreshInventory(directory);
      try {
        final own = Secrets(
          authority: opened.authority,
          scratchDirectory: () async => directory.path,
        );
        final secret = valueOf(
          await own.import(
            words: [...List.filled(11, 'abandon'), 'about'],
            language: Language.english,
          ),
        );
        valueOf(
          await opened.inventory.registerWallet(
            localWallet('one', secret.id.hex),
          ),
        );
        final foreign = Secrets(
          authority: unlockedSessionAuthority(),
          scratchDirectory: () async => directory.path,
        );
        final handle = valueOf(await foreign.fetch(secret.id));
        expect(
          await opened.inventory.createRecoverbullBackup(secret: handle),
          isA<Err>(),
        );
        expect(valueOf(await opened.inventory.listDerivations()), isEmpty);
      } finally {
        await opened.inventory.close();
        await opened.admission.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
