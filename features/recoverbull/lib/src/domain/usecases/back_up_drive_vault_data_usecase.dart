import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:primitives/primitives.dart';

import '../recoverbull_failure.dart';

enum DriveVaultDataBackup {
  pending,
  verified,
  willRetry,
  notConfigured,
  unknown,
}

typedef DriveVaultDataChoice = ({
  DriveBackupState state,
  Future<DriveVaultDataBackup> Function(StorageAccount) save,
});

typedef DriveVaultDataOffer = ({
  StorageAccount account,
  DriveVaultDataChoice? choice,
});

/// Offers data backup only after the account for the vault is known. A data
/// failure is never a vault failure or a reason to roll back its receipt.
final class BackUpDriveVaultDataUsecase {
  final Future<Result<StorageAccount, RecoverBullFailure>> Function() _connect;
  final Future<DriveVaultDataChoice?> Function(StorageAccount) _inspect;

  const BackUpDriveVaultDataUsecase(this._connect, this._inspect);

  factory BackUpDriveVaultDataUsecase.using(
    Future<Result<StorageAccount, RecoverBullFailure>> Function() connect,
    BackupMetadata dataBackup,
  ) => BackUpDriveVaultDataUsecase(connect, (account) async {
    final inspected = await dataBackup.inspectDriveBackup(account);
    return inspected.fold(
      (offer) => (
        state: offer.state,
        save: (account) => _save(dataBackup, offer, account),
      ),
      (_) => null,
    );
  });

  Future<Result<DriveVaultDataOffer, RecoverBullFailure>> prepare() async {
    final connected = await _connect();
    if (connected case Err(:final failure)) return Err(failure);
    final account = (connected as Ok<StorageAccount, RecoverBullFailure>).value;
    return Ok((account: account, choice: await _inspect(account)));
  }

  Future<DriveVaultDataBackup> execute(
    DriveVaultDataChoice choice,
    StorageAccount writtenVaultAccount,
  ) => choice.save(writtenVaultAccount);

  static Future<DriveVaultDataBackup> _save(
    BackupMetadata capability,
    DriveBackupOffer offer,
    StorageAccount writtenVaultAccount,
  ) async {
    final result = await capability.backUpToDrive(
      offer,
      writtenVaultAccount: writtenVaultAccount,
    );
    if (result case Err(failure: BackupMetadataStalePlanFailure())) {
      // Refresh once but never silently consent to a different selection.
      await capability.inspectDriveBackup(writtenVaultAccount);
      return DriveVaultDataBackup.notConfigured;
    }
    return switch (result) {
      Ok(value: DriveBackupCopiesVerified()) => DriveVaultDataBackup.verified,
      Ok(value: DriveBackupConfiguredForRetry()) =>
        DriveVaultDataBackup.willRetry,
      Ok(value: DriveBackupNotConfiguredForAccount()) =>
        DriveVaultDataBackup.notConfigured,
      Err() => DriveVaultDataBackup.unknown,
    };
  }
}
