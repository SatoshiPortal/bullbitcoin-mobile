import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/data/secrets_vault_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:secrets/secrets.dart' as custody;
import 'package:secrets/testing.dart';

import 'support/inventory.dart';

void main() {
  test('French data restore counts do not present zero as one', () {
    final strings = lookupRecoverBullLocalizations(const Locale('fr'));
    final notice = strings.recoverbullRestoreCounts(0, 0, 'Bull Backup');
    expect(RegExp(r'\b0\b').allMatches(notice), hasLength(2));
    expect(notice, contains('dans Bull Backup'));
  });

  test('a French mnemonic is sealed and restores to the same seed', () async {
    FakeSecureStoragePlatform().install();
    final fixture = await VaultInventoryFixture.open();
    final secrets = custody.Secrets(
      authority: fixture.authority,
      scratchDirectory: () async => '.',
    );
    // Published BIP39 zero-entropy vector in French, never a user's wallet.
    final words = [...List.filled(11, 'abaisser'), 'abeille'];
    final secret = switch (await secrets.import(
      words: words,
      language: custody.Language.french,
    )) {
      Ok(:final value) => value,
      Err() => throw StateError('public vector import failed'),
    };
    await fixture.add(secret.id);
    final repository = SecretsVaultRepository(secrets, fixture.inventory);

    final backup = switch (await repository.create(
      VaultContext(fingerprint: secret.id, network: BitcoinNetwork.mainnet),
    )) {
      Ok(:final value) => value,
      Err(:final failure) => fail('vault creation failed: $failure'),
    };

    // The vault carries the words' language: restoring them as English would
    // derive another seed, hence another fingerprint.
    switch (await secrets.trash(secret.id)) {
      case Ok():
        break;
      case Err(:final failure):
        fail('trash failed: $failure');
    }
    final restored = await secrets.recoverbull.restore(
      vault: custody.EncryptedVault(json: repository.encode(backup.vault)),
      key: backup.key,
    );
    switch (restored) {
      case Ok(:final value):
        expect(value.secret.id, secret.id);
      case Err(:final failure):
        fail('vault restoration failed: $failure');
    }
  });
}
