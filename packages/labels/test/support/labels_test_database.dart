import 'package:drift/drift.dart';
import 'package:labels/labels_table.dart';

import 'labels_test_database.drift.dart';

/// The labels table alone, so tests can drive freezes and labels directly.
/// [LabelsDatabase] owns the migration from v1; this in-memory helper starts
/// at the current revision.
@DriftDatabase(tables: [LabelsTable])
class LabelsTestDatabase extends $LabelsTestDatabase {
  LabelsTestDatabase(super.executor);

  @override
  int get schemaVersion => 1;
}
