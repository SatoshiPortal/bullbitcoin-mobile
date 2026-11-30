import 'package:primitives/primitives.dart' show Failure;

/// Closed set of every failure the labels feature surfaces to the user.
/// `sealed` keeps it closed (exhaustive switches; no foreign variants). Pure
/// Dart — the user-facing message lives in the presentation extension
/// `label_failure_l10n.dart`, never here.
sealed class LabelFailure extends Failure {
  const LabelFailure([super.logMessage]);
}

/// The note is longer than a label may carry.
final class LabelNoteTooLongFailure extends LabelFailure {
  final int maxLength;

  const LabelNoteTooLongFailure({required this.maxLength, String? logMessage})
    : super(logMessage);
}

/// The note contains a character that cannot be carried in a BIP21 URI.
/// [character] is the user's own input, not an internal detail, so it is safe
/// to show back to them.
final class LabelNoteForbiddenCharacterFailure extends LabelFailure {
  final String character;

  const LabelNoteForbiddenCharacterFailure({
    required this.character,
    String? logMessage,
  }) : super(logMessage);
}

/// The chosen file is larger than the import limit.
final class LabelsFileTooLargeFailure extends LabelFailure {
  final int maxBytes;

  const LabelsFileTooLargeFailure({required this.maxBytes, String? logMessage})
    : super(logMessage);
}

/// The file is not a BIP-329 labels file, or is malformed.
final class LabelsFileUnreadableFailure extends LabelFailure {
  const LabelsFileUnreadableFailure([super.logMessage]);
}

/// The file parsed, but contains no labels.
final class LabelsFileEmptyFailure extends LabelFailure {
  const LabelsFileEmptyFailure([super.logMessage]);
}

/// The file is valid BIP-329, but an entry carries a reference the app
/// cannot accept — a txid that is not 64 hex characters, a malformed
/// `txid:vout` outpoint, or an invalid xpub.
final class LabelsFileInvalidEntryFailure extends LabelFailure {
  const LabelsFileInvalidEntryFailure([super.logMessage]);
}

/// The file uses a label name the app reserves for its own system labels.
/// Importing it would collide with labels the app manages itself.
final class LabelsFileReservedNameFailure extends LabelFailure {
  const LabelsFileReservedNameFailure([super.logMessage]);
}

/// Writing the export file failed. Distinct from the user cancelling the save
/// dialog, which is not a failure at all and is not reported.
final class LabelsExportFailure extends LabelFailure {
  const LabelsExportFailure([super.logMessage]);
}

/// Owner storage is not prepared yet or the device keystore is locked.
final class LabelsStorageNotReadyFailure extends LabelFailure {
  const LabelsStorageNotReadyFailure();
}

/// The label inventory changed while the restore preview was open.
/// The caller withdrew its authorization while a backup operation ran; nothing
/// of the transaction was kept.
final class LabelBackupRevokedFailure extends LabelFailure {
  const LabelBackupRevokedFailure();
}

final class LabelBackupStalePlanFailure extends LabelFailure {
  const LabelBackupStalePlanFailure();
}

/// Catch-all. [logMessage] is for logs ONLY and MUST never reach the UI —
/// the presentation extension returns the shared generic string.
final class LabelUnexpectedFailure extends LabelFailure {
  const LabelUnexpectedFailure([super.logMessage]);
}

// ---------------------------------------------------------------------------
// Legacy labels rescue and verified export.
//
// The rescue refuses to declare a complete annotations-only export unless the
// legacy rows are proven authoritative, every row survives the current import
// path exactly and the saved document is read back byte for byte. None of these
// failures carries a path, a reference, label text or an engine message.
// ---------------------------------------------------------------------------

/// Another lifecycle holder owns the coordination lease. Nothing was read.
final class LegacyLabelsBusyFailure extends LabelFailure {
  const LegacyLabelsBusyFailure();
}

/// Why the legacy labels cannot be proven authoritative.
enum LegacyLabelsUnprovenReason {
  /// The legacy database file is missing, with no sidecar that could explain
  /// it. A missing file is never "zero labels".
  sourceMissing,

  /// Sidecars survive without their main file.
  sourceOrphaned,

  /// A non-empty rollback journal could undo an unfinished write.
  sourceHotJournal,

  /// A retirement is pending for the source.
  sourceRetirementPending,

  /// A quarantined copy of the source or of one of its sidecars survives.
  sourceQuarantined,

  /// The source could not be opened or read.
  sourceUnreadable,

  /// The source schema is not one this rescue knows how to read.
  schemaUnsupported,

  /// The labels table is missing. That is not an empty labels table.
  labelsTableMissing,

  /// The labels table does not have the shape its schema version requires.
  labelsTableMalformed,

  /// A marker is required and has not been published.
  markerMissing,

  /// The marker is temporary, truncated, malformed or contradictory.
  markerUnreadable,

  /// The marker is retiring or retired.
  markerNotImporting,

  /// The modern labels store exists where a version-11 source proves it never
  /// existed.
  modernLabelsPresent,

  /// The marker admits the labels owner, so the legacy rows are no longer the
  /// complete source.
  labelsAdmitted,

  /// The marker and the source version contradict each other.
  markerContradiction,
}

/// The source and its coordination state cannot prove a complete export.
final class LegacyLabelsUnprovenFailure extends LabelFailure {
  final LegacyLabelsUnprovenReason reason;

  const LegacyLabelsUnprovenFailure(this.reason);
}

/// At least one legacy row cannot survive the current BIP-329 import path
/// exactly: unknown type, privileged system marker, a label the importer would
/// sanitize or truncate, an invalid reference, or a collision after import.
/// The whole export is refused, never partially emitted.
final class LegacyLabelsNotRepresentableFailure extends LabelFailure {
  const LegacyLabelsNotRepresentableFailure();
}

/// Which bound the source or its projection exceeded.
enum LegacyLabelsBound { rows, reference, label, document }

/// The projection exceeded a bound, so its completeness cannot be claimed.
final class LegacyLabelsBoundsFailure extends LabelFailure {
  final LegacyLabelsBound bound;

  /// The limit that applies to [bound], in rows or UTF-8 bytes.
  final int limit;

  const LegacyLabelsBoundsFailure({required this.bound, required this.limit});
}

/// The encoded document did not decode and re-import to the exact ordered
/// tuples it was built from. Nothing may be offered to the user.
final class LegacyLabelsVerificationFailure extends LabelFailure {
  const LegacyLabelsVerificationFailure();
}

/// Catch-all for the rescue capture. Never carries user content, a path or an
/// engine message.
final class LegacyLabelsUnexpectedFailure extends LabelFailure {
  const LegacyLabelsUnexpectedFailure();
}

/// The saved labels document could not be written.
final class LegacyLabelsExportSaveFailure extends LabelFailure {
  const LegacyLabelsExportSaveFailure();
}

/// The user dismissed the save dialog. Retryable, and never a success.
final class LegacyLabelsExportSaveCancelled extends LabelFailure {
  const LegacyLabelsExportSaveCancelled();
}

/// The selected-document picker failed.
final class LegacyLabelsExportPickFailure extends LabelFailure {
  const LegacyLabelsExportPickFailure();
}

/// The user dismissed the reselection of the saved document. The export is not
/// verified, so it is a retryable outcome and never a success.
final class LegacyLabelsExportPickCancelled extends LabelFailure {
  const LegacyLabelsExportPickCancelled();
}

/// The reselected document could not be read.
final class LegacyLabelsExportReadFailure extends LabelFailure {
  const LegacyLabelsExportReadFailure();
}

/// The reselected document no longer exists.
final class LegacyLabelsExportMissingFailure extends LabelFailure {
  const LegacyLabelsExportMissingFailure();
}

/// The reselected document is larger than the exported document. The bound is
/// the exact exported size, so a longer file can never match.
final class LegacyLabelsExportTooLargeFailure extends LabelFailure {
  final int maxBytes;

  const LegacyLabelsExportTooLargeFailure({required this.maxBytes});
}

/// The reselected bytes differ from the exported document: wrong file, empty
/// file or a partial copy. Only an exact ordered match verifies the export.
final class LegacyLabelsExportMismatchFailure extends LabelFailure {
  const LegacyLabelsExportMismatchFailure();
}

/// Verification was requested before any save of this export succeeded.
///
/// The latest save attempt failed or was cancelled, so there is no document
/// this capability may treat as its own evidence. Retryable: save again first.
final class LegacyLabelsExportOutdatedFailure extends LabelFailure {
  const LegacyLabelsExportOutdatedFailure();
}

/// A save or verification of this export is still running.
///
/// The overlapping call was refused before opening a dialog, so the two steps
/// can never interleave on one capability. Retryable once the running step
/// returns.
final class LegacyLabelsExportBusyFailure extends LabelFailure {
  const LegacyLabelsExportBusyFailure();
}
