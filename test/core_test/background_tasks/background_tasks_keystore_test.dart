import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/background_wallet_storage_guard.dart';

/// Headless sync can open admitted descriptors without seed or PIN access.
void main() {
  group('background tasks stay out of the keystore', () {
    test('the task set contains only the shared refresh and known jobs', () {
      expect(
        BackgroundTask.values.map((t) => t.name),
        unorderedEquals([
          'wallets-sync',
          'ark-renewal',
          'swaps-claim',
          'bitcoin-sync',
          'liquid-sync',
          'swaps-sync',
          'logs-prune',
          'background-refresh',
        ]),
      );
    });

    test('the handler reaches no secret-mutating use case', () {
      final bootstrap = File('lib/background_bootstrap.dart')
          .readAsStringSync();
      final walletSetup = File(
        'packages/background_tasks/lib/src/wallet_task_setup.dart',
      ).readAsStringSync();
      expectOnlyBackgroundWalletStorage(
        bootstrap: bootstrap,
        walletSetup: walletSetup,
      );
      final source = '$bootstrap\n$walletSetup';
      for (final mutating in [
        'ImportWalletUsecase',
        'CreateDefaultWalletsUsecase',
        'DeleteWalletUsecase',
        'DeleteSecretUsecase',
        'RestoreVaultUsecase',
        'CreateEncryptedVaultUsecase',
        '.recoverbull.restore(',
        '.trash(',
        '.import(',
        '.generate(',
      ]) {
        expect(source, isNot(contains(mutating)), reason: mutating);
      }
    });

    test('swap claims read only their own swap secrets', () {
      final setup = File('lib/background_swap_claims.dart').readAsStringSync();
      const imports = [
        "import 'package:secrets/secrets.dart' show Secrets;",
        "import 'package:secrets/storage.dart' show backgroundSwapKeychain;",
      ];
      var remaining = setup;
      for (final allowed in imports) {
        expect(setup, contains(allowed));
        remaining = remaining.replaceFirst(allowed, '');
      }
      expect(remaining, isNot(contains('package:secrets')));
      expect(setup, contains('backgroundSwapKeychain()'));
      // Secrets is used for its static database opener only: no instance,
      // so no session, seed or swap master key can be reached.
      expect(
        RegExp(r'\bSecrets\.(\w+)')
            .allMatches(setup)
            .map((match) => match.group(1))
            .toSet(),
        {'databaseOpener'},
      );
      expect(setup, isNot(matches(RegExp(r'\bSecrets\('))));
      expect(setup, isNot(contains('swapKeychain')));
    });
  });
}
