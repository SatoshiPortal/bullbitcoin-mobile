import 'dart:async';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/src/backup_metadata_summary.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  test(
    'publishes only confirmed summaries and keeps them on a read failure',
    () async {
      const failure = Err<BackupSummary, BackupMetadataFailure>(
        BackupMetadataUnexpectedFailure(),
      );
      final first = Completer<Result<BackupSummary, BackupMetadataFailure>>();
      const known = BackupSummary(
        enabled: true,
        destination: BackupDestination.folder,
      );
      final responses = [
        first.future,
        Future<Result<BackupSummary, BackupMetadataFailure>>.value(
          const Ok(known),
        ),
        Future<Result<BackupSummary, BackupMetadataFailure>>.value(failure),
        Future<Result<BackupSummary, BackupMetadataFailure>>.value(
          const Ok(BackupSummary.off),
        ),
      ].iterator;
      final summary = BackupMetadataEntrySummary(() {
        responses.moveNext();
        return responses.current;
      });
      addTearDown(summary.dispose);

      final pending = summary.refresh();
      expect(summary.value, isNull);
      first.complete(failure);
      await pending;
      expect(summary.value, isNull);
      await summary.refresh();
      expect(summary.value, same(known));
      await summary.refresh();
      expect(summary.value, same(known));
      await summary.refresh();
      expect(summary.value, same(BackupSummary.off));
    },
  );
}
