import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

import 'support/open_inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('vault creation records its own path', () async {
    final directory = await vaultTestDirectory('vault-reservation-');
    final opened = await openFreshInventory(directory);
    final inventory = opened.inventory;
    final secrets = Secrets(
      scratchDirectory: () async => directory.path,
      authority: opened.authority,
    );
    try {
      final secret = valueOf(
        await secrets.import(
          words: const [
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'abandon',
            'about',
          ],
          language: Language.english,
        ),
      );
      expect(
        await inventory.createRecoverbullBackup(secret: secret),
        isA<Err>(),
      );
      expect(valueOf(await inventory.listDerivations()), isEmpty);
      valueOf(
        await inventory.registerWallet(localWallet('one', secret.id.hex)),
      );
      final backups = (await Future.wait([
        inventory.createRecoverbullBackup(secret: secret),
        inventory.createRecoverbullBackup(secret: secret),
      ])).map(valueOf).toList();
      final paths = backups
          .map(
            (backup) =>
                (jsonDecode(backup.vault.json) as Map<String, dynamic>)['path'],
          )
          .toSet();
      final rows = valueOf(await inventory.listDerivations());
      expect(paths, hasLength(2));
      expect(rows.map((row) => row.path).toSet(), paths);
      expect(rows.every((row) => row.application == 'backup_money'), isTrue);
      for (final backup in backups) {
        expect(
          await secrets.recoverbull.fingerprint(
            vault: backup.vault,
            key: backup.key,
          ),
          isA<Ok>(),
        );
      }
    } finally {
      await inventory.close();
      await opened.admission.close();
      await directory.delete(recursive: true);
    }
  });
}
