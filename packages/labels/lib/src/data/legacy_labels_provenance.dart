import 'dart:io';

import 'package:labels/src/data/file_family.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';

/// Decides whether the legacy labels rows are still the complete, admitted
/// source, using only the published marker and the modern store's file family.
///
/// Version 11 proves the source never fed the modern labels store, because
/// admission migrates it to 16 first. It still requires that no modern labels
/// family exists and that a marker, if published, is an unestablished
/// import that never admitted labels.
///
/// Versions 12-16 are a partially migrated source. They require an established
/// importing marker that does not admit labels. A marker of an initial-fresh
/// cutover means no legacy database existed; rows at the legacy path would then
/// be writes no owner imports, so they block the claim.
Future<Result<void, LabelFailure>> verifyLegacyLabelsProvenance({
  required int schemaVersion,
  required int rowCount,
  required Directory coordinationDirectory,
  required File modernLabelsDatabase,
  required ExclusiveAdmission admission,
}) async {
  if (schemaVersion == 11 && _modernLabelsFamilyPresent(modernLabelsDatabase)) {
    return const Err(
      LegacyLabelsUnprovenFailure(
        LegacyLabelsUnprovenReason.modernLabelsPresent,
      ),
    );
  }
  final marker = await inspectCutoverMarker(
    coordinationDirectory,
    admission: admission,
  );
  switch (marker) {
    case Ok(:final value):
      if (value.sourceSchemaVersion != splitV1SourceSchemaVersion ||
          !value.origins.containsKey('labels')) {
        return const Err(
          LegacyLabelsUnprovenFailure(
            LegacyLabelsUnprovenReason.markerContradiction,
          ),
        );
      }
      if (value.admittedOwners.contains('labels')) {
        return const Err(
          LegacyLabelsUnprovenFailure(
            LegacyLabelsUnprovenReason.labelsAdmitted,
          ),
        );
      }
      if (schemaVersion == 11) {
        // A v11 source was never prepared. An established or fresh-origin
        // marker says otherwise.
        if (value.sourceEstablished || value.initialFresh) {
          return const Err(
            LegacyLabelsUnprovenFailure(
              LegacyLabelsUnprovenReason.markerContradiction,
            ),
          );
        }
        return const Ok(null);
      }
      if (!value.sourceEstablished) {
        return const Err(
          LegacyLabelsUnprovenFailure(
            LegacyLabelsUnprovenReason.markerContradiction,
          ),
        );
      }
      if (value.initialFresh && rowCount != 0) {
        return const Err(
          LegacyLabelsUnprovenFailure(
            LegacyLabelsUnprovenReason.markerContradiction,
          ),
        );
      }
      return const Ok(null);
    case Err(:final failure):
      // A version-11 source may predate any cutover, so no marker is fine.
      // Every other marker state, including a temporary one, is a refusal.
      if (schemaVersion == 11 && failure is CutoverMarkerMissing) {
        return const Ok(null);
      }
      return Err(
        LegacyLabelsUnprovenFailure(switch (failure) {
          CutoverMarkerMissing() => LegacyLabelsUnprovenReason.markerMissing,
          CutoverMarkerNotImporting() =>
            LegacyLabelsUnprovenReason.markerNotImporting,
          CutoverMarkerUnsupported() || CutoverMarkerUnreadable() =>
            LegacyLabelsUnprovenReason.markerUnreadable,
        }),
      );
  }
}

bool _modernLabelsFamilyPresent(File file) {
  for (final suffix in ['', '-wal', '-shm', '-journal', '.retire-pending']) {
    if (fileMemberPresent('${file.path}$suffix')) return true;
  }
  // A quarantined copy proves the modern store existed even when its current
  // path is empty.
  return quarantineMemberPresent(file);
}
