import '../backup_metadata_failure.dart';
import '../ports/backup_secrets_port.dart';
import 'backup_content.dart';
import 'discovered_backup.dart';

/// Adds a live provider check to the captured Secrets session. Both owners
/// consult it without refreshing authorization or asking the user.
final class DriveRestoreScope implements BackupSessionRef {
  final BackupSessionRef secrets;
  final bool Function() _accountCurrent;
  final List<BackupWallet> matchedWallets;

  const DriveRestoreScope(
    this.secrets,
    this._accountCurrent, {
    this.matchedWallets = const [],
  });

  DriveRestoreScope withWallets(List<BackupWallet> wallets) =>
      DriveRestoreScope(secrets, _accountCurrent, matchedWallets: wallets);

  @override
  String get view => secrets.view;

  BackupMetadataFailure? get failure => !secrets.isCurrent
      ? const BackupMetadataScopeChangedFailure()
      : !_accountCurrent()
      ? const BackupMetadataAccountChangedFailure()
      : null;

  @override
  bool get isCurrent => failure == null;
}

typedef DriveRestoreMatch = ({
  DiscoveredBackup backup,
  DriveRestoreScope scope,
  int unmatchedAccounts,
  Future<void> Function() close,
});
