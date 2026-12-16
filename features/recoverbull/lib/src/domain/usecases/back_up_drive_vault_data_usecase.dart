import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart'
    show BackupDestination, StorageAccount;
import 'package:primitives/primitives.dart';

import '../recoverbull_failure.dart';

enum DriveVaultDataBackup {
  pending,
  verified,
  willRetry,
  notConfigured,
  changeNotApplied,
  unknown,
  elsewhere,
}

typedef DriveVaultDataChoice = ({
  DriveBackupState state,
  bool differentDriveAccount,
  Future<DriveVaultDataBackup> Function(StorageAccount) save,
});

typedef DriveVaultDataOffer = ({
  StorageAccount account,
  DriveVaultDataChoice? choice,
});

/// Reads the provisional choice locally and binds consent to the actual
/// account before any vault or data is saved.
final class BackUpDriveVaultDataUsecase {
  final Future<Result<StorageAccount, RecoverBullFailure>> Function() _connect;
  final Future<DriveVaultDataChoice?> Function(StorageAccount) _inspect;
  final Future<DriveBackupState?> Function() _readLocalDefault;

  const BackUpDriveVaultDataUsecase(
    this._connect,
    this._inspect, {
    required this._readLocalDefault,
  });

  factory BackUpDriveVaultDataUsecase.using(
    Future<Result<StorageAccount, RecoverBullFailure>> Function() connect,
    BackupMetadata dataBackup,
  ) => BackUpDriveVaultDataUsecase(
    connect,
    (account) async {
      final inspected = await dataBackup.inspectDriveBackup(account);
      return inspected.fold(
        (offer) => (
          state: offer.state,
          differentDriveAccount: offer.isDifferentDriveAccount,
          save: (account) => _save(dataBackup, offer, account),
        ),
        (_) => null,
      );
    },
    readLocalDefault: () async => (await dataBackup.localSummary()).fold(
      (summary) => !summary.enabled
          ? DriveBackupState.off
          : summary.destination == BackupDestination.googleDrive
          ? DriveBackupState.sameAccount
          : DriveBackupState.elsewhere,
      (_) => null,
    ),
  );

  Future<DriveBackupState?> localDefault() => _readLocalDefault();

  Future<Result<DriveVaultDataOffer, RecoverBullFailure>> prepare() async {
    final connected = await _connect();
    if (connected case Err(:final failure)) return Err(failure);
    final account = (connected as Ok<StorageAccount, RecoverBullFailure>).value;
    return Ok((account: account, choice: await _inspect(account)));
  }

  /// Turns the data backup on for the account that just read the vault. It
  /// never moves an active backup: another destination is only reported.
  Future<DriveVaultDataBackup> reactivate(StorageAccount account) async {
    final choice = await _inspect(account);
    if (choice == null) return DriveVaultDataBackup.unknown;
    if (choice.state == DriveBackupState.elsewhere) {
      return DriveVaultDataBackup.elsewhere;
    }
    return choice.save(account);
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
    return switch (result) {
      Ok(value: DriveBackupCopiesVerified()) => DriveVaultDataBackup.verified,
      Ok(value: DriveBackupConfiguredForRetry()) =>
        DriveVaultDataBackup.willRetry,
      Ok(value: DriveBackupNotConfiguredForAccount()) =>
        DriveVaultDataBackup.notConfigured,
      Ok(value: DriveBackupChangeNotApplied()) =>
        DriveVaultDataBackup.changeNotApplied,
      Err() => DriveVaultDataBackup.unknown,
    };
  }
}
