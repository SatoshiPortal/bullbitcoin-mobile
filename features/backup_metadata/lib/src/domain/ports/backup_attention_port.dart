import 'backup_secrets_port.dart';

/// Shows, at most once per incident, that an automatic backup could not save
/// the wallet metadata.
///
/// The journal decides whether a view may announce; the port only shows the
/// alert of the session it is given, and does nothing when that session has
/// ended.
abstract interface class BackupAttentionPort {
  /// Shows the alert of [session], or nothing when that session has ended.
  Future<void> announce(BackupSessionRef session);
}
