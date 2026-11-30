import 'dart:io';
import 'dart:typed_data';

import 'package:file_system/file_system.dart';
import 'package:labels/rescue.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/data/legacy_rescue_serial_queue.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Reads the validated annotations-only snapshot. Production delegates to
/// [LegacyLabelsRescue.capture]; tests inject a scripted source.
typedef LegacyLabelsCapture =
    Future<Result<LegacyLabelsSnapshot, LabelFailure>> Function({
      required File legacyDatabase,
      required Directory coordinationDirectory,
      required File modernLabelsDatabase,
    });

/// The real labels capabilities of the terminal rescue.
///
/// It holds the latest validated snapshot privately and never publishes a path,
/// a digest or label content: the ports see only a count and an opaque local
/// revision. A capture compares the exact validated bytes, so a same-count edit
/// still increments the revision and forces a new save.
final class LegacyLabelsAdapter
    implements
        LegacyLabelsSnapshotPort,
        LegacyLabelsSavePort,
        LegacyLabelsVerifyPort {
  static const _legacyDatabaseName = 'bullbitcoin_sqlite.sqlite';
  static const _coordinationDirectoryName = 'storage-coordination';
  static const _modernLabelsDatabasePath = 'databases/labels.sqlite';

  final File _legacyDatabase;
  final Directory _coordinationDirectory;
  final File _modernLabelsDatabase;
  final FileSystem _fileSystem;
  final LegacyLabelsCapture _capture;
  final LegacyRescueSerialQueue _queue = LegacyRescueSerialQueue();

  /// The last successful validated bytes. Kept only to compare the next
  /// capture; it is never handed to a save or a readback after a failure.
  Uint8List? _lastBytes;

  int _revision = 0;

  /// The export a save or readback may use. `null` while no capture succeeded,
  /// and after any failed capture.
  VerifiedLegacyLabelsExport? _export;

  LegacyLabelsAdapter({
    required Directory documents,
    required Directory support,
    FileSystem? fileSystem,
    LegacyLabelsCapture? capture,
  }) : _legacyDatabase = File('${documents.path}/$_legacyDatabaseName'),
       _coordinationDirectory = Directory(
         '${support.path}/$_coordinationDirectoryName',
       ),
       _modernLabelsDatabase = File(
         '${support.path}/$_modernLabelsDatabasePath',
       ),
       _fileSystem = fileSystem ?? const FileSystem.open(),
       _capture = capture ?? _captureLegacyLabels;

  @override
  Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>> capture() =>
      _queue.run(_captureSnapshot);

  @override
  Future<Result<void, LegacyRescueFailure>> save() => _queue.run(_save);

  @override
  Future<Result<void, LegacyRescueFailure>> verify() => _queue.run(_verify);

  Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>>
  _captureSnapshot() async {
    final result = await _capture(
      legacyDatabase: _legacyDatabase,
      coordinationDirectory: _coordinationDirectory,
      modernLabelsDatabase: _modernLabelsDatabase,
    );
    switch (result) {
      case Err(:final failure):
        // A failed capture invalidates save and verify until the next success.
        // The last successful revision and bytes stay only so the next capture
        // can tell whether the authoritative data actually changed.
        _export = null;
        return Err(_captureFailure(failure));
      case Ok(:final value):
        final snapshot = value;
        final bytes = snapshot.bytes;
        final previous = _lastBytes;
        final unchanged =
            _revision > 0 && previous != null && _sameBytes(previous, bytes);
        if (!unchanged) {
          _revision++;
          _lastBytes = Uint8List.fromList(bytes);
          _export = VerifiedLegacyLabelsExport(snapshot);
        } else {
          // The bytes are the last successful ones, but a failed capture since
          // then discarded the export: rebuild it without a new revision.
          _export ??= VerifiedLegacyLabelsExport(snapshot);
        }
        return Ok(
          LegacyLabelsSnapshotStatus(
            count: snapshot.count,
            revision: _revision,
          ),
        );
    }
  }

  Future<Result<void, LegacyRescueFailure>> _save() async {
    final export = _export;
    if (export == null) {
      // No successful capture stands behind a save: the latest attempt failed
      // or none has run.
      return const Err(LegacyRescueLabelsSnapshotUnavailableFailure());
    }
    final result = await export.save(_fileSystem);
    return result.fold(
      (value) => const Ok<void, LegacyRescueFailure>(null),
      (failure) => Err(_saveFailure(failure)),
    );
  }

  Future<Result<void, LegacyRescueFailure>> _verify() async {
    final export = _export;
    if (export == null) {
      return const Err(LegacyRescueLabelsSnapshotUnavailableFailure());
    }
    final result = await export.verify(_fileSystem);
    return result.fold(
      (value) => const Ok<void, LegacyRescueFailure>(null),
      (failure) => Err(_verifyFailure(failure)),
    );
  }

  /// Every capture failure is bounded to the labels section: the seed rescue
  /// and its attestation stay usable.
  LegacyRescueFailure _captureFailure(LabelFailure _) =>
      const LegacyRescueLabelsSnapshotUnavailableFailure();

  LegacyRescueFailure _saveFailure(LabelFailure failure) {
    return switch (failure) {
      LegacyLabelsExportSaveCancelled() =>
        const LegacyRescueLabelsSaveCancelledFailure(),
      _ => const LegacyRescueLabelsUnavailableFailure(),
    };
  }

  LegacyRescueFailure _verifyFailure(LabelFailure failure) {
    return switch (failure) {
      LegacyLabelsExportPickCancelled() =>
        const LegacyRescueLabelsVerifyCancelledFailure(),
      // A document larger than the export is a different file; a document that
      // differs within the exported bound is a wrong, empty or partial copy.
      LegacyLabelsExportTooLargeFailure() =>
        const LegacyRescueLabelsWrongFileFailure(),
      LegacyLabelsExportMismatchFailure() =>
        const LegacyRescueLabelsPartialFileFailure(),
      LegacyLabelsExportReadFailure() || LegacyLabelsExportMissingFailure() =>
        const LegacyRescueLabelsFileUnreadableFailure(),
      LegacyLabelsExportOutdatedFailure() =>
        const LegacyRescueLabelsOutdatedFailure(),
      _ => const LegacyRescueLabelsUnavailableFailure(),
    };
  }

  static Future<Result<LegacyLabelsSnapshot, LabelFailure>>
  _captureLegacyLabels({
    required File legacyDatabase,
    required Directory coordinationDirectory,
    required File modernLabelsDatabase,
  }) => LegacyLabelsRescue.capture(
    legacyDatabase: legacyDatabase,
    coordinationDirectory: coordinationDirectory,
    modernLabelsDatabase: modernLabelsDatabase,
  );

  static bool _sameBytes(Uint8List left, Uint8List right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}
