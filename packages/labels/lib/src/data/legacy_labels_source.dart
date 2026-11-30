import 'dart:convert';
import 'dart:io';

import 'package:labels/src/data/file_family.dart';
import 'package:labels/src/domain/label_entity.dart';
import 'package:labels/src/domain/legacy_label_annotation.dart';
import 'package:labels/src/domain/primitive/label_system.dart';
import 'package:labels/src/domain/primitive/label_type.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:meta/meta.dart';
import 'package:sqlite3/sqlite3.dart';

/// Why the legacy labels table is not a proven, complete annotation source.
enum LegacyLabelsSourceProblem {
  missing,
  orphanedSidecar,
  hotJournal,
  retirementPending,
  quarantine,
  unreadable,
  unsupportedSchema,
  missingTable,
  malformedTable,
}

/// A row-level refusal: the row exists but cannot survive the import exactly.
final class LegacyLabelsNotRepresentable implements Exception {
  const LegacyLabelsNotRepresentable();
}

/// The source exceeds a bound the rescue refuses to cross.
final class LegacyLabelsBoundsExceeded implements Exception {
  final LegacyLabelsBound bound;
  final int limit;

  const LegacyLabelsBoundsExceeded({required this.bound, required this.limit});
}

/// The source could not be read as an authoritative labels table.
final class LegacyLabelsSourceRejected implements Exception {
  final LegacyLabelsSourceProblem problem;

  const LegacyLabelsSourceRejected(this.problem);
}

/// The rows selected from one legacy labels table, in deterministic order.
final class LegacyLabelsSourceRead {
  /// Whether the file reports 11 (the pre-cutover shape) or 12-16 (a partial
  /// failed migration to the published schema).
  final int schemaVersion;

  final List<LegacyLabelAnnotation> annotations;

  LegacyLabelsSourceRead({
    required this.schemaVersion,
    required List<LegacyLabelAnnotation> annotations,
  }) : annotations = List.unmodifiable(annotations);
}

/// Receives every statement the reader is about to run.
///
/// Test-only: production passes none, so the reader has no observer.
typedef LegacyLabelsSourceObserver = void Function(String statement);

/// Reads the legacy `labels` table read-only, under an already-held exclusive
/// coordination lease.
///
/// Opening a WAL-mode source read-only makes SQLite create its `-shm` shared
/// memory index (and, when the `-wal` is gone, an empty `-wal`); both are
/// SQLite coordination for the read and remain after close. The reader itself
/// runs no migration, no checkpoint, no `PRAGMA` with a persistent effect and
/// no statement that changes data; it opens the file with [OpenMode.readOnly]
/// and reads the row count and the tuples in one `BEGIN`/`ROLLBACK`
/// transaction so foreign keys are never enforced and no write is possible.
final class LegacyLabelsSourceReader {
  /// A hard bound before rows are materialized.
  static const maxRows = 10000;

  /// A reference longer than this is not a legacy reference this app wrote.
  static const maxReferenceBytes = 512;

  /// `LabelEntity` truncates a label to 50 UTF-16 code units; 200 UTF-8 bytes
  /// is the most those code units can occupy.
  static const maxLabelBytes = 200;

  /// Receives every statement the reader runs. Test-only: production leaves it
  /// null, so the reader has no observer.
  @visibleForTesting
  final LegacyLabelsSourceObserver? statementObserver;

  const LegacyLabelsSourceReader({@visibleForTesting this.statementObserver});

  LegacyLabelsSourceRead read(File file) {
    try {
      _requireFamily(file);
    } on FileSystemException {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.unreadable,
      );
    }
    final Database database;
    try {
      database = sqlite3.open(file.path, mode: OpenMode.readOnly);
    } on SqliteException {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.unreadable,
      );
    }
    var begun = false;
    try {
      _execute(database, 'PRAGMA busy_timeout = 500');
      _execute(database, 'BEGIN');
      begun = true;
      final version = database.userVersion;
      if (version < 11 || version > 16) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.unsupportedSchema,
        );
      }
      final referenceColumn = version == 11 ? 'ref' : 'reference';
      _requireShape(database, version, referenceColumn);
      final count = _select(
        database,
        'SELECT COUNT(*) AS count FROM labels',
      ).single['count'];
      if (count is! int) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.malformedTable,
        );
      }
      if (count > maxRows) {
        throw const LegacyLabelsBoundsExceeded(
          bound: LegacyLabelsBound.rows,
          limit: maxRows,
        );
      }
      _requireBoundedProjection(database, referenceColumn);
      _requireDecodableProjection(database, referenceColumn);
      final rows = _select(
        database,
        'SELECT label, type, $referenceColumn FROM labels '
        'ORDER BY type, $referenceColumn, label',
      );
      // The count and the tuples are read in the same transaction; a mismatch
      // means the table is not the stable source the count claimed.
      if (rows.length != count) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.malformedTable,
        );
      }
      return LegacyLabelsSourceRead(
        schemaVersion: version,
        annotations: _project(rows, referenceColumn),
      );
    } on SqliteException {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.unreadable,
      );
    } finally {
      if (begun) {
        try {
          _execute(database, 'ROLLBACK');
        } on SqliteException {
          // The read already happened; a failed rollback of a read-only
          // transaction changes nothing.
        }
      }
      database.close();
    }
  }

  ResultSet _select(
    Database database,
    String statement, [
    List<Object?> parameters = const [],
  ]) {
    statementObserver?.call(statement);
    return database.select(statement, parameters);
  }

  void _execute(Database database, String statement) {
    statementObserver?.call(statement);
    database.execute(statement);
  }

  /// The longest supported type identifier, in UTF-8 bytes.
  ///
  /// Derived from the identifiers [_types] maps, so a `type` value longer than
  /// this cannot name a supported annotation kind. Tests pin the bound from
  /// both sides: the longest identifier stays readable, one byte more is
  /// refused.
  static final int maxTypeBytes = _types.keys
      .map((type) => utf8.encode(type).length)
      .reduce((longest, bytes) => bytes > longest ? bytes : longest);

  /// Refuses a mistyped or oversized projected value before the sorted select
  /// can materialize the table.
  ///
  /// One probe runs in the caller's transaction and stops at the first
  /// offending row. It selects only `typeof()` tags and `octet_length()`
  /// integers, so no projected text or blob reaches a result row:
  /// `octet_length()` reports the stored UTF-8 byte count, whereas `length()`
  /// stops at the first NUL character and a `CAST(.. AS BLOB)` copied the whole
  /// value before its size could be compared. All three projected columns are
  /// bounded, including the short `type` tag, and [_project] keeps the
  /// byte-for-byte contract for values that pass.
  void _requireBoundedProjection(Database database, String referenceColumn) {
    final probe = _select(
      database,
      'SELECT typeof(label) AS label_type, typeof(type) AS type_type, '
      'typeof($referenceColumn) AS reference_type, '
      'octet_length(label) AS label_bytes, '
      'octet_length(type) AS type_bytes, '
      'octet_length($referenceColumn) AS reference_bytes '
      'FROM labels '
      "WHERE typeof(label) <> 'text' OR typeof(type) <> 'text' "
      "OR typeof($referenceColumn) <> 'text' "
      'OR octet_length(label) > $maxLabelBytes '
      'OR octet_length(type) > $maxTypeBytes '
      'OR octet_length($referenceColumn) > $maxReferenceBytes '
      'LIMIT 1',
    );
    if (probe.isEmpty) return;
    final row = probe.single;
    if (row['label_type'] != 'text' ||
        row['type_type'] != 'text' ||
        row['reference_type'] != 'text') {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.malformedTable,
      );
    }
    final typeBytes = row['type_bytes'];
    final referenceBytes = row['reference_bytes'];
    final labelBytes = row['label_bytes'];
    if (typeBytes is! int || referenceBytes is! int || labelBytes is! int) {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.malformedTable,
      );
    }
    if (typeBytes > maxTypeBytes) {
      // Longer than any supported tag: this column does not carry the tags the
      // projection understands, so the table is not the one this reader means.
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.malformedTable,
      );
    }
    if (referenceBytes > maxReferenceBytes) {
      throw const LegacyLabelsBoundsExceeded(
        bound: LegacyLabelsBound.reference,
        limit: maxReferenceBytes,
      );
    }
    if (labelBytes > maxLabelBytes) {
      throw const LegacyLabelsBoundsExceeded(
        bound: LegacyLabelsBound.label,
        limit: maxLabelBytes,
      );
    }
    // The probe only returns a row when one of the conditions above holds.
    throw const LegacyLabelsSourceRejected(
      LegacyLabelsSourceProblem.malformedTable,
    );
  }

  /// Refuses a stored value the locked SQLite text decoder would shorten before
  /// Dart sees it.
  ///
  /// The locked `sqlite3` binds every TEXT column through `utf8.decode`
  /// (`memory.dart`, `Utf8Utils.readString`), and Dart's `Utf8Decoder`
  /// discards a leading byte-order mark (U+FEFF). A stored `"\uFEFFnote"`
  /// therefore reaches [_project] as `"note"`: the missing code point is no
  /// longer visible to the representability checks, so the export would claim
  /// an exact copy of a value it already changed. The probe recognizes that
  /// stored prefix inside SQLite and reads back only the constant `1`, never
  /// the value itself. It runs in the caller's transaction after
  /// [_requireBoundedProjection], so every row it scans is already text within
  /// its byte bound.
  ///
  /// This is the only initial code point the locked decoder drops. A U+FEFF
  /// after the first code point survives, and a malformed sequence still fails
  /// the decode rather than passing through shortened.
  void _requireDecodableProjection(Database database, String referenceColumn) {
    final probe = _select(
      database,
      'SELECT 1 AS leading_bom FROM labels '
      "WHERE hex(substr(label, 1, 1)) = 'EFBBBF' "
      "OR hex(substr(type, 1, 1)) = 'EFBBBF' "
      "OR hex(substr($referenceColumn, 1, 1)) = 'EFBBBF' "
      'LIMIT 1',
    );
    if (probe.isEmpty) return;
    throw const LegacyLabelsNotRepresentable();
  }

  static const _types = {
    'tx': LabelType.transaction,
    'address': LabelType.address,
    'pubkey': LabelType.publicKey,
    'input': LabelType.input,
    'output': LabelType.output,
    'xpub': LabelType.extendedPublicKey,
  };

  void _requireFamily(File file) {
    if (fileMemberPresent('${file.path}.retire-pending')) {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.retirementPending,
      );
    }
    final main = fileMemberPresent(file.path);
    if (!main) {
      for (final suffix in ['-wal', '-shm', '-journal']) {
        if (fileMemberPresent('${file.path}$suffix')) {
          throw const LegacyLabelsSourceRejected(
            LegacyLabelsSourceProblem.orphanedSidecar,
          );
        }
      }
      throw const LegacyLabelsSourceRejected(LegacyLabelsSourceProblem.missing);
    }
    if (file.lengthSync() == 0) {
      // An empty file is not an empty labels table, and SQLite would either
      // refuse it or recreate a schema from nothing.
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.unreadable,
      );
    }
    final journal = File('${file.path}-journal');
    if (fileMemberPresent(journal.path) && journal.lengthSync() > 0) {
      // SQLite would have to roll the journal back, which a read-only
      // connection cannot do. Refuse rather than read a half-applied state.
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.hotJournal,
      );
    }
    if (quarantineMemberPresent(file)) {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.quarantine,
      );
    }
  }

  void _requireShape(Database database, int version, String referenceColumn) {
    final table = _select(
      database,
      "SELECT type FROM sqlite_master WHERE name = 'labels'",
    ).toList();
    if (table.isEmpty) {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.missingTable,
      );
    }
    if (table.length != 1 || table.single['type'] != 'table') {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.malformedTable,
      );
    }
    final columns = <String, ({String type, bool notNull})>{};
    for (final row in _select(
      database,
      "SELECT name, type, \"notnull\" FROM pragma_table_info('labels')",
    )) {
      final name = row['name'];
      final type = row['type'];
      final notNull = row['notnull'];
      if (name is! String || type is! String || notNull is! int) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.malformedTable,
        );
      }
      if (columns.containsKey(name)) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.malformedTable,
        );
      }
      columns[name] = (type: type.toUpperCase(), notNull: notNull == 1);
    }
    // The exact column set each schema version declares. A table that grew or
    // lost a column, or that swapped `ref` for `reference`, is not the table
    // this version means.
    final expected = version == 11
        ? {'label', 'ref', 'type', 'origin', 'spendable'}
        : {'id', 'label', 'reference', 'type', 'origin'};
    if (columns.length != expected.length ||
        !columns.keys.toSet().containsAll(expected)) {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.malformedTable,
      );
    }
    for (final required in ['label', 'type', referenceColumn]) {
      final column = columns[required];
      if (column == null || column.type != 'TEXT' || !column.notNull) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.malformedTable,
        );
      }
    }
    final forbidden = version == 11 ? 'reference' : 'ref';
    if (columns.containsKey(forbidden)) {
      throw const LegacyLabelsSourceRejected(
        LegacyLabelsSourceProblem.malformedTable,
      );
    }
  }

  List<LegacyLabelAnnotation> _project(ResultSet rows, String referenceColumn) {
    final annotations = <LegacyLabelAnnotation>[];
    final seen = <({String label, String reference})>{};
    for (final row in rows) {
      final label = row['label'];
      final typeName = row['type'];
      final reference = row[referenceColumn];
      if (label is! String || typeName is! String || reference is! String) {
        throw const LegacyLabelsSourceRejected(
          LegacyLabelsSourceProblem.malformedTable,
        );
      }
      final type = _types[typeName];
      if (type == null) throw const LegacyLabelsNotRepresentable();
      if (utf8.encode(reference).length > maxReferenceBytes) {
        throw const LegacyLabelsBoundsExceeded(
          bound: LegacyLabelsBound.reference,
          limit: maxReferenceBytes,
        );
      }
      if (utf8.encode(label).length > maxLabelBytes) {
        throw const LegacyLabelsBoundsExceeded(
          bound: LegacyLabelsBound.label,
          limit: maxLabelBytes,
        );
      }
      // The importer trims labels, strips control characters and truncates
      // them to 50 units. A label that changes under any of those would not
      // survive as written, so it blocks the complete export.
      final entity = _validate(type, label, reference);
      if (entity.label != label) {
        throw const LegacyLabelsNotRepresentable();
      }
      if (_hasUnrepresentableReference(reference) ||
          LabelSystem.isSystemLabel(label)) {
        throw const LegacyLabelsNotRepresentable();
      }
      // Import upserts on (label, reference): a second row with the same pair
      // would silently replace the first one.
      if (!seen.add((label: label, reference: reference))) {
        throw const LegacyLabelsNotRepresentable();
      }
      annotations.add(
        LegacyLabelAnnotation(type: type, reference: reference, label: label),
      );
    }
    return annotations;
  }

  LabelEntity _validate(LabelType type, String label, String reference) {
    try {
      return LabelEntity(id: 0, type: type, label: label, reference: reference);
    } on LabelValidationException {
      throw const LegacyLabelsNotRepresentable();
    }
  }

  static bool _hasUnrepresentableReference(String reference) {
    if (reference.isEmpty || reference != reference.trim()) return true;
    for (final unit in reference.codeUnits) {
      if (unit < 0x20 || unit == 0x7F) return true;
    }
    return false;
  }
}
