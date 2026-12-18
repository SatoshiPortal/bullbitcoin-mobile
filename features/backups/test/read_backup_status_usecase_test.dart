import 'package:backups/src/domain/read_backup_status_usecase.dart';
import 'package:backups/src/domain/test_wallet_backup_failure.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart' as recoverbull;
import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

class _Inventory extends Fake implements WalletInventory {
  @override
  Future<Result<WalletSelection, SecretFailure>> walletsForNetwork(
    Network network,
  ) async => Ok(
    walletSelectionForTesting([
      walletRegistrationForTesting(
        id: 'wallet',
        network: network,
        secretFingerprint: Fingerprint('12345678'),
        isDefault: true,
      ),
    ]),
  );
}

class _Environment extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.mainnet);
}

void main() {
  test('a failed vault read is not a confirmed absence', () async {
    final read = ReadBackupStatusUsecase(
      _Inventory(),
      _Environment(),
      (_, _) async => const Ok((
        encryptedVaultTested: false,
        physicalBackupTested: false,
        latestEncryptedBackup: null,
        latestPhysicalBackup: null,
      )),
      (_) async => const Err(recoverbull.RecoverBullUnexpectedFailure()),
    );

    expect(
      await read.execute(),
      isA<Err<BackupStatusSummary, TestWalletBackupFailure>>(),
    );
  });
}
