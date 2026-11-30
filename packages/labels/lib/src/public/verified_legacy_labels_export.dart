import 'dart:typed_data';

import 'package:file_system/file_system.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:labels/src/domain/legacy_labels_snapshot.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// The proof that the user saved the complete legacy labels document and,
/// separately, selected that saved document back byte for byte.
///
/// The proof is deliberately two user-driven steps behind two buttons: [save]
/// opens the save dialog and writes the exact snapshot; [verify] asks the user
/// to reselect that saved document through a fresh picker, reads it back with a
/// bound of the exported size and compares the bytes in order. A successful
/// save alone is never evidence, and [verify] refuses before opening a picker
/// until the latest save has succeeded.
///
/// Each successful save invalidates any earlier verification. A failed or
/// cancelled save leaves the export unverified too: the previous verification
/// must never stand in for a document the current attempt did not write. One
/// save or verify may run at a time; an overlapping call is refused with
/// [LegacyLabelsExportBusyFailure] before it can open a dialog.
///
/// A zero-annotation snapshot needs no file: [save] and [verify] succeed
/// immediately, without saving, opening a picker or clearing temporary copies.
/// Picker temporary copies are cleared best-effort after every save and verify
/// attempt; that cleanup can neither turn an exact match into a failure nor
/// replace the failure that was already decided.
///
/// The copied bytes live only in this short-lived capability and are never
/// exposed. No path, reference, label text or document content is published
/// through a failure or a log.
final class VerifiedLegacyLabelsExport {
  /// The deterministic document name the save dialog proposes.
  static const fileName = 'bull_labels_bip329.jsonl';

  /// The MIME type the platform save dialog receives.
  static const mimeType = 'application/json';

  /// How many annotations the document carries. Zero means the source had no
  /// annotation and the export needed no file.
  final int count;

  final Uint8List _bytes;
  bool _saved;
  bool _verified;
  bool _busy;

  /// Takes the complete projection returned by the rescue.
  ///
  /// [snapshot] is copied here: this capability never adds, drops or reorders a
  /// row, and a later mutation of the caller's snapshot cannot change what is
  /// saved or what a reselected document is compared against. A zero-annotation
  /// snapshot is already satisfied.
  VerifiedLegacyLabelsExport(LegacyLabelsSnapshot snapshot)
    : count = snapshot.count,
      _bytes = Uint8List.fromList(snapshot.bytes),
      _saved = false,
      _verified = snapshot.isEmpty,
      _busy = false;

  bool get isEmpty => count == 0;

  /// True only while the document of the latest successful save has been read
  /// back byte for byte. A new save attempt clears it, and a zero-annotation
  /// export is verified without one.
  bool get isVerified => _verified;

  /// The save step: opens the native save dialog and writes [count] annotations.
  ///
  /// A dismissed dialog or a failed write leaves this export unverified, so an
  /// older verification cannot be reused by accident.
  @useResult
  Future<Result<void, LabelFailure>> save(FileSystem fileSystem) {
    if (isEmpty) return Future.value(const Ok<void, LabelFailure>(null));
    return _exclusive(() => _save(fileSystem));
  }

  /// The verification step: reselects the saved document and proves the bytes.
  ///
  /// Refuses with [LegacyLabelsExportOutdatedFailure] before opening a picker
  /// when no save of this export has succeeded. A cancelled, unreadable or
  /// different document leaves [isVerified] false and keeps the saved state, so
  /// the user can retry the same document without saving it again.
  @useResult
  Future<Result<void, LabelFailure>> verify(FileSystem fileSystem) {
    if (isEmpty) return Future.value(const Ok<void, LabelFailure>(null));
    return _exclusive(() => _verify(fileSystem));
  }

  Future<Result<void, LabelFailure>> _save(FileSystem fileSystem) async {
    // A new attempt voids the previous proof before anything else happens.
    _saved = false;
    _verified = false;
    try {
      switch (await fileSystem.save(
        filename: fileName,
        bytes: Uint8List.fromList(_bytes),
        mimeType: mimeType,
      )) {
        case Err():
          return const Err(LegacyLabelsExportSaveFailure());
        case Ok(value: false):
          return const Err(LegacyLabelsExportSaveCancelled());
        case Ok():
          break;
      }
      _saved = true;
      return const Ok<void, LabelFailure>(null);
    } finally {
      await _clearTemporaryFiles(fileSystem);
    }
  }

  Future<Result<void, LabelFailure>> _verify(FileSystem fileSystem) async {
    _verified = false;
    try {
      if (!_saved) return const Err(LegacyLabelsExportOutdatedFailure());

      final PickedDocument document;
      switch (await fileSystem.pick()) {
        case Err():
          return const Err(LegacyLabelsExportPickFailure());
        case Ok(value: null):
          return const Err(LegacyLabelsExportPickCancelled());
        case Ok(:final PickedDocument value):
          document = value;
      }

      final Uint8List read;
      switch (await fileSystem.read(document, maxBytes: _bytes.length)) {
        case Err(:final failure):
          return Err(switch (failure) {
            FileSystemTooLargeFailure() => LegacyLabelsExportTooLargeFailure(
              maxBytes: _bytes.length,
            ),
            FileSystemMissingFailure() =>
              const LegacyLabelsExportMissingFailure(),
            _ => const LegacyLabelsExportReadFailure(),
          });
        case Ok(:final Uint8List value):
          read = value;
      }

      if (!_sameBytes(read, _bytes)) {
        return const Err(LegacyLabelsExportMismatchFailure());
      }
      _verified = true;
      return const Ok<void, LabelFailure>(null);
    } finally {
      await _clearTemporaryFiles(fileSystem);
    }
  }

  /// Serialises the two steps inside this short-lived capability. The check and
  /// the claim happen before the first suspension, so an overlapping call is
  /// refused without a dialog of its own.
  Future<Result<void, LabelFailure>> _exclusive(
    Future<Result<void, LabelFailure>> Function() body,
  ) {
    if (_busy) {
      return Future.value(const Err(LegacyLabelsExportBusyFailure()));
    }
    _busy = true;
    return body().whenComplete(() => _busy = false);
  }

  static Future<void> _clearTemporaryFiles(FileSystem fileSystem) async {
    // Best effort. A leftover picker copy is harmless, and its failure never
    // changes the outcome decided above.
    if (await fileSystem.clearTemporaryFiles() case Err()) {
      // Intentionally ignored.
    }
  }

  static bool _sameBytes(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}
