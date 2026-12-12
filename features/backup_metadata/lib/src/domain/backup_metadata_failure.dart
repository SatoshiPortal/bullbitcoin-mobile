import 'package:primitives/primitives.dart';

/// Recoverable data backup outcomes; translated in presentation only.
sealed class BackupMetadataFailure extends Failure {
  const BackupMetadataFailure();
}

/// The app database is not at the current schema yet (background run).
final class BackupMetadataNotReadyFailure extends BackupMetadataFailure {
  const BackupMetadataNotReadyFailure();
}

/// Another engine is holding the journal guard. Try again shortly.
final class BackupMetadataBusyFailure extends BackupMetadataFailure {
  const BackupMetadataBusyFailure();
}

/// The backup selection or restore preview no longer matches its consent.
final class BackupMetadataStalePlanFailure extends BackupMetadataFailure {
  const BackupMetadataStalePlanFailure();
}

/// A content exceeds the limits the reader accepts.
final class BackupMetadataTooLargeFailure extends BackupMetadataFailure {
  const BackupMetadataTooLargeFailure();
}

/// The view the operation started in is no longer the active one. Nothing
/// was published or applied.
final class BackupMetadataScopeChangedFailure extends BackupMetadataFailure {
  const BackupMetadataScopeChangedFailure();
}

/// The archive does not fit this phone's data (a conflicting BIP85 record, an
/// ambiguous public wallet). Nothing was written for that part.
final class BackupMetadataIncompatibleFailure extends BackupMetadataFailure {
  const BackupMetadataIncompatibleFailure();
}

/// The account behind the destination is not the one the user confirmed.
/// Nothing is sent until they reconnect and choose again.
final class BackupMetadataAccountChangedFailure extends BackupMetadataFailure {
  const BackupMetadataAccountChangedFailure();
}

/// The location that a wallet edit reuses can no longer be reached as it was
/// confirmed: its grant was revoked or its account changed. The user must
/// choose the location again; nothing opened a picker.
final class BackupMetadataAccessLostFailure extends BackupMetadataFailure {
  const BackupMetadataAccessLostFailure();
}

/// Another BULL engine on this journal is letting the user choose a location
/// right now. Nothing changed; trying again in a moment works.
final class BackupMetadataPickInProgressFailure extends BackupMetadataFailure {
  const BackupMetadataPickInProgressFailure();
}

/// The user dismissed the system screen that chooses or authorizes the
/// location. Nothing changed.
final class BackupMetadataCancelledFailure extends BackupMetadataFailure {
  const BackupMetadataCancelledFailure();
}

/// Discovery exhausted its storage or decryption budget.
final class BackupMetadataScanIncompleteFailure extends BackupMetadataFailure {
  const BackupMetadataScanIncompleteFailure();
}

final class BackupMetadataUnexpectedFailure extends BackupMetadataFailure {
  const BackupMetadataUnexpectedFailure();
}
