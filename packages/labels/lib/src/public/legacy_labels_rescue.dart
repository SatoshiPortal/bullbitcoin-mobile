import 'dart:io';

import 'package:labels/src/data/bip329_codec.dart';
import 'package:labels/src/data/legacy_labels_projection.dart';
import 'package:labels/src/data/legacy_labels_provenance.dart';
import 'package:labels/src/data/legacy_labels_source.dart';
import 'package:labels/src/domain/legacy_labels_snapshot.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// Read-only legacy labels snapshot for the FSS9 rescue flow.
///
/// The caller composes this capability behind the rescue authorization; it
/// grants no write, no migration and no recovery of its own.
abstract final class LegacyLabelsRescue {
  /// The hard row bound of a legacy labels table.
  static const maxRows = LegacyLabelsSourceReader.maxRows;

  /// The longest reference the projection accepts, in UTF-8 bytes.
  static const maxReferenceBytes = LegacyLabelsSourceReader.maxReferenceBytes;

  /// The longest label the projection accepts, in UTF-8 bytes.
  static const maxLabelBytes = LegacyLabelsSourceReader.maxLabelBytes;

  /// The import limit the produced document must stay within.
  static const maxDocumentBytes = Bip329LabelsCodec.maxImportBytes;

  /// Reads, proves and encodes every legacy label annotation.
  ///
  /// The exclusive [NativeFileGate] lease on `lifecycle.lock` in
  /// [coordinationDirectory] spans the marker inspection and the row select,
  /// so no foreground cutover can move the source or publish admission while
  /// this function decides what is authoritative. Acquiring the lease creates
  /// that directory and lock file when absent; they are coordination state,
  /// never user data.
  ///
  /// The legacy database is opened read-only and read inside one
  /// `BEGIN`/`ROLLBACK` transaction. Opening a WAL-mode source this way makes
  /// SQLite create its `-shm` index (and an empty `-wal` when none exists);
  /// those are its coordination for the read and stay behind. The main file
  /// and an existing `-wal` are never migrated, checkpointed or written. Any
  /// doubt — missing or quarantined family, hot journal, unsupported or
  /// contradictory schema, an admitted labels owner, a row that cannot survive
  /// import, a bound — returns an [Err] and nothing partial.
  ///
  /// Pass [admission] when the rescue flow already holds the exclusive lease
  /// for [coordinationDirectory] — that is, the `lifecycle.lock` lease in that
  /// same directory — such as around a seed read; this function then neither
  /// acquires nor closes it. Without it, the lease is acquired for this call
  /// and always released. A closed admission is a programmer error.
  ///
  /// An empty result is [LegacyLabelsSnapshot.isEmpty] with empty bytes, and it
  /// is returned only after a successful select that returned zero rows.
  @useResult
  static Future<Result<LegacyLabelsSnapshot, LabelFailure>> capture({
    required File legacyDatabase,
    required Directory coordinationDirectory,
    required File modernLabelsDatabase,
    ExclusiveAdmission? admission,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final leased = admission != null;
    if (admission != null && !admission.isOpen) {
      throw ArgumentError.value(
        admission,
        'admission',
        'The exclusive lease is already closed',
      );
    }
    ExclusiveAdmission? owned;
    try {
      final ExclusiveAdmission lease;
      if (admission != null) {
        lease = admission;
      } else {
        final LifecycleAdmission acquired;
        try {
          acquired = await NativeFileGate(
            File('${coordinationDirectory.path}/lifecycle.lock'),
          ).acquire(exclusive: true, timeout: timeout);
        } on LifecycleException catch (error) {
          return Err(switch (error.reason) {
            'busy' || 'runtime_still_open' => const LegacyLabelsBusyFailure(),
            _ => const LegacyLabelsUnexpectedFailure(),
          });
        }
        if (acquired is! ExclusiveAdmission) {
          return const Err(LegacyLabelsUnexpectedFailure());
        }
        lease = acquired;
        owned = acquired;
      }
      final LegacyLabelsSourceRead read;
      try {
        read = const LegacyLabelsSourceReader().read(legacyDatabase);
      } on LegacyLabelsSourceRejected catch (rejection) {
        return Err(_unproven(rejection.problem));
      } on LegacyLabelsNotRepresentable {
        return const Err(LegacyLabelsNotRepresentableFailure());
      } on LegacyLabelsBoundsExceeded catch (exceeded) {
        return Err(
          LegacyLabelsBoundsFailure(
            bound: exceeded.bound,
            limit: exceeded.limit,
          ),
        );
      } on Exception {
        return const Err(LegacyLabelsUnexpectedFailure());
      }
      final proven = await verifyLegacyLabelsProvenance(
        schemaVersion: read.schemaVersion,
        rowCount: read.annotations.length,
        coordinationDirectory: coordinationDirectory,
        modernLabelsDatabase: modernLabelsDatabase,
        admission: lease,
      );
      if (proven case Err(:final failure)) return Err(failure);
      return LegacyLabelsProjection.project(read.annotations);
    } finally {
      if (!leased) {
        try {
          await owned?.close();
        } on LifecycleException {
          // A failed close keeps the OS lock held, which the next attempt
          // reports as contention. Nothing was written.
        }
      }
    }
  }
}

LegacyLabelsUnprovenFailure _unproven(LegacyLabelsSourceProblem problem) =>
    LegacyLabelsUnprovenFailure(switch (problem) {
      LegacyLabelsSourceProblem.missing =>
        LegacyLabelsUnprovenReason.sourceMissing,
      LegacyLabelsSourceProblem.orphanedSidecar =>
        LegacyLabelsUnprovenReason.sourceOrphaned,
      LegacyLabelsSourceProblem.hotJournal =>
        LegacyLabelsUnprovenReason.sourceHotJournal,
      LegacyLabelsSourceProblem.retirementPending =>
        LegacyLabelsUnprovenReason.sourceRetirementPending,
      LegacyLabelsSourceProblem.quarantine =>
        LegacyLabelsUnprovenReason.sourceQuarantined,
      LegacyLabelsSourceProblem.unreadable =>
        LegacyLabelsUnprovenReason.sourceUnreadable,
      LegacyLabelsSourceProblem.unsupportedSchema =>
        LegacyLabelsUnprovenReason.schemaUnsupported,
      LegacyLabelsSourceProblem.missingTable =>
        LegacyLabelsUnprovenReason.labelsTableMissing,
      LegacyLabelsSourceProblem.malformedTable =>
        LegacyLabelsUnprovenReason.labelsTableMalformed,
    });
