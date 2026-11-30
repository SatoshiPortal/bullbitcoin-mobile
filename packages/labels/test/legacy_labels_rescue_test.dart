import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labels/src/data/legacy_labels_source.dart';
import 'package:labels/src/domain/label_entity.dart';
import 'package:labels/rescue.dart';
import 'package:labels/src/data/bip329_codec.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

/// 64 hex characters, obviously synthetic: never a real transaction.
const _txid =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

const _origin = '[00000000/84h/1h/0h]';

void main() {
  late Directory root;
  late File legacy;
  late Directory coordination;
  late File modern;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('legacy-labels-rescue-');
    legacy = File('${root.path}/bullbitcoin_sqlite.sqlite');
    coordination = Directory('${root.path}/support/storage-coordination');
    modern = File('${root.path}/support/databases/labels.sqlite');
  });

  tearDown(() async {
    await LifecycleAdmission.retryQuarantined();
    await root.delete(recursive: true);
  });

  const v11Columns =
      'label TEXT NOT NULL, ref TEXT NOT NULL, type TEXT NOT NULL, '
      'origin TEXT NULL, spendable INTEGER NULL';
  const v12Columns =
      'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'label TEXT NOT NULL, reference TEXT NOT NULL, type TEXT NOT NULL, '
      'origin TEXT NULL';

  /// Creates the legacy database at [version] with the declared labels table.
  void createSource({
    required int version,
    required String columns,
    String tableName = 'labels',
    List<List<Object?>> rows = const [],
    List<String> insertColumns = const ['label', 'ref', 'type'],
    bool createTable = true,
  }) {
    final database = sqlite3.open(legacy.path);
    try {
      if (createTable) {
        database.execute('CREATE TABLE $tableName ($columns)');
      }
      if (rows.isNotEmpty) {
        final placeholders = List.filled(insertColumns.length, '?').join(',');
        final statement = database.prepare(
          'INSERT INTO labels (${insertColumns.join(',')}) '
          'VALUES ($placeholders)',
        );
        try {
          for (final row in rows) {
            statement.execute(row);
          }
        } finally {
          statement.close();
        }
      }
      database.userVersion = version;
    } finally {
      database.close();
    }
  }

  void createV11({
    List<List<Object?>> rows = const [],
    int version = 11,
    String? columns,
    List<String> insertColumns = const ['label', 'ref', 'type'],
    bool createTable = true,
  }) => createSource(
    version: version,
    columns: columns ?? v11Columns,
    rows: rows,
    insertColumns: insertColumns,
    createTable: createTable,
  );

  void createV16({
    List<List<Object?>> rows = const [],
    int version = 16,
    String? columns,
    List<String> insertColumns = const ['label', 'reference', 'type'],
    bool createTable = true,
  }) => createSource(
    version: version,
    columns: columns ?? v12Columns,
    rows: rows,
    insertColumns: insertColumns,
    createTable: createTable,
  );

  Future<void> publishMarker({
    int version = 2,
    String protocol = 'split-v1',
    int sourceSchemaVersion = 16,
    bool initialFresh = false,
    bool sourceEstablished = true,
    String state = 'importing',
    Map<String, String> origins = const {'labels': 'legacy'},
    List<String> admittedOwners = const [],
  }) async {
    coordination.createSync(recursive: true);
    final marker = {
      'version': version,
      'protocol': protocol,
      'sourceSchemaVersion': sourceSchemaVersion,
      'state': state,
      'initialFresh': initialFresh,
      'sourceEstablished': sourceEstablished,
      'origins': origins,
      'admittedOwners': admittedOwners,
      if (state != 'importing')
        'retire': {'intentAt': 1, 'doneSteps': <String>[]},
    };
    File('${coordination.path}/split-v1.json')
        .writeAsStringSync(jsonEncode(marker));
  }

  Future<Result<LegacyLabelsSnapshot, LabelFailure>> capture() =>
      LegacyLabelsRescue.capture(
        legacyDatabase: legacy,
        coordinationDirectory: coordination,
        modernLabelsDatabase: modern,
        timeout: Duration.zero,
      );

  Future<LabelFailure> captureFailure() async {
    final result = await capture();
    expect(result, isA<Err<LegacyLabelsSnapshot, LabelFailure>>());
    return (result as Err<LegacyLabelsSnapshot, LabelFailure>).failure;
  }

  Future<LegacyLabelsSnapshot> captureSnapshot() async {
    final result = await capture();
    expect(result, isA<Ok<LegacyLabelsSnapshot, LabelFailure>>());
    return (result as Ok<LegacyLabelsSnapshot, LabelFailure>).value;
  }

  Matcher unproven(LegacyLabelsUnprovenReason reason) =>
      isA<LegacyLabelsUnprovenFailure>().having(
        (failure) => failure.reason,
        'reason',
        reason,
      );

  group('lease', () {
    test('an externally held lease is used and left open', () async {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      final admission = await NativeFileGate(
        File('${coordination.path}/lifecycle.lock'),
      ).acquire(exclusive: true, timeout: Duration.zero) as ExclusiveAdmission;
      try {
        final first = await LegacyLabelsRescue.capture(
          legacyDatabase: legacy,
          coordinationDirectory: coordination,
          modernLabelsDatabase: modern,
          admission: admission,
        ) as Ok<LegacyLabelsSnapshot, LabelFailure>;
        expect(first.value.count, 1);
        expect(admission.isOpen, isTrue);
        final second = await LegacyLabelsRescue.capture(
          legacyDatabase: legacy,
          coordinationDirectory: coordination,
          modernLabelsDatabase: modern,
          admission: admission,
        ) as Ok<LegacyLabelsSnapshot, LabelFailure>;
        expect(second.value.bytes, first.value.bytes);
        expect(admission.isOpen, isTrue);
      } finally {
        await admission.close();
      }
    });

    test('a lease held elsewhere is reported as busy', () async {
      createV11();
      final held = await NativeFileGate(
        File('${coordination.path}/lifecycle.lock'),
      ).acquire(exclusive: true, timeout: Duration.zero) as ExclusiveAdmission;
      try {
        expect(await captureFailure(), isA<LegacyLabelsBusyFailure>());
      } finally {
        await held.close();
      }
    });

    test('a closed external lease is a programmer error', () async {
      createV11();
      final admission = await NativeFileGate(
        File('${coordination.path}/lifecycle.lock'),
      ).acquire(exclusive: true, timeout: Duration.zero) as ExclusiveAdmission;
      await admission.close();
      await expectLater(
        LegacyLabelsRescue.capture(
          legacyDatabase: legacy,
          coordinationDirectory: coordination,
          modernLabelsDatabase: modern,
          admission: admission,
        ),
        throwsArgumentError,
      );
    });
  });

  group('source family', () {
    test('a missing file is never zero labels', () async {
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.sourceMissing),
      );
    });

    test('sidecars without their main file are orphaned', () async {
      for (final suffix in ['-wal', '-shm', '-journal']) {
        File('${legacy.path}$suffix').writeAsStringSync('');
        expect(
          await captureFailure(),
          unproven(LegacyLabelsUnprovenReason.sourceOrphaned),
        );
        File('${legacy.path}$suffix').deleteSync();
      }
    });

    test('a non-empty rollback journal fails closed', () async {
      createV11();
      File('${legacy.path}-journal').writeAsBytesSync([1, 2, 3]);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.sourceHotJournal),
      );
    });

    test('an empty rollback journal is not hot', () async {
      createV11();
      File('${legacy.path}-journal').writeAsBytesSync([]);
      expect(
        await captureSnapshot(),
        isA<LegacyLabelsSnapshot>().having(
          (snapshot) => snapshot.isEmpty,
          'isEmpty',
          isTrue,
        ),
      );
    });

    test('a retirement marker on the file fails closed', () async {
      createV11();
      File('${legacy.path}.retire-pending').writeAsStringSync('');
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.sourceRetirementPending),
      );
    });

    test('a quarantined copy of the family fails closed', () async {
      createV11();
      File('${legacy.path}.unreadable-1').writeAsStringSync('');
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.sourceQuarantined),
      );
    });

    test('a quarantined sidecar also fails closed', () async {
      createV11();
      File('${legacy.path}-wal.unreadable-2').writeAsStringSync('');
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.sourceQuarantined),
      );
    });

    test('an empty file is unreadable, not an empty table', () async {
      legacy.writeAsBytesSync([]);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.sourceUnreadable),
      );
    });

    test('a schema outside 11..16 fails closed', () async {
      for (final version in [10, 17]) {
        createV11(version: version);
        expect(
          await captureFailure(),
          unproven(LegacyLabelsUnprovenReason.schemaUnsupported),
        );
        legacy.deleteSync();
      }
    });

    test('a missing labels table is not an empty table', () async {
      createSource(version: 11, columns: v11Columns, createTable: false);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsTableMissing),
      );
    });

    test('a view named labels is not the table', () async {
      createSource(version: 11, columns: v11Columns, tableName: 'real_labels');
      final database = sqlite3.open(legacy.path);
      database.execute('CREATE VIEW labels AS SELECT * FROM real_labels');
      database.close();
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsTableMalformed),
      );
    });

    test('the wrong reference column for the version is malformed', () async {
      createSource(version: 11, columns: v12Columns);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsTableMalformed),
      );
      legacy.deleteSync();
      createSource(version: 16, columns: v11Columns);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsTableMalformed),
      );
    });

    test('an extra column is not the declared shape', () async {
      createSource(version: 11, columns: '$v11Columns, extra TEXT NULL');
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsTableMalformed),
      );
    });

    test('a nullable label or reference is malformed', () async {
      createSource(
        version: 11,
        columns:
            'label TEXT NULL, ref TEXT NULL, type TEXT NOT NULL, '
            'origin TEXT NULL, spendable INTEGER NULL',
      );
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsTableMalformed),
      );
    });
  });

  group('provenance', () {
    test('a version-11 source needs no marker', () async {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      final snapshot = await captureSnapshot();
      expect(snapshot.count, 1);
      expect(
        snapshot.annotations.single.reference,
        'plain-placeholder-reference',
      );
    });

    test(
      'a version-11 source with a modern labels file is not the source',
      () async {
        createV11();
        modern.parent.createSync(recursive: true);
        modern.writeAsBytesSync([1]);
        expect(
          await captureFailure(),
          unproven(LegacyLabelsUnprovenReason.modernLabelsPresent),
        );
      },
    );

    test(
      'a version-11 source with only a modern sidecar is not the source',
      () async {
        for (final suffix in ['-wal', '-shm', '-journal', '.retire-pending']) {
          createV11();
          modern.parent.createSync(recursive: true);
          File('${modern.path}$suffix').writeAsBytesSync([1]);
          expect(
            await captureFailure(),
            unproven(LegacyLabelsUnprovenReason.modernLabelsPresent),
          );
          File('${modern.path}$suffix').deleteSync();
          legacy.deleteSync();
        }
      },
    );

    test('a quarantine copy of the modern store proves it existed', () async {
      createV11();
      modern.parent.createSync(recursive: true);
      File('${modern.path}.unreadable-3').writeAsBytesSync([1]);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.modernLabelsPresent),
      );
    });

    test('an admitted labels owner ends the legacy source', () async {
      createV11();
      await publishMarker(admittedOwners: ['labels']);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.labelsAdmitted),
      );
    });

    test('a marker without a labels origin contradicts version 11', () async {
      createV11();
      await publishMarker(origins: {'secrets': 'legacy'});
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerContradiction),
      );
    });

    test('a marker targeting another schema contradicts version 11', () async {
      createV11();
      await publishMarker(sourceSchemaVersion: 15);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerContradiction),
      );
    });

    test(
      'an established marker contradicts an unmigrated version 11',
      () async {
        createV11();
        await publishMarker();
        expect(
          await captureFailure(),
          unproven(LegacyLabelsUnprovenReason.markerContradiction),
        );
      },
    );

    test('a fresh cutover contradicts a version 11 file', () async {
      createV11();
      await publishMarker(
        initialFresh: true,
        sourceEstablished: false,
        origins: {'labels': 'fresh'},
      );
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerContradiction),
      );
    });

    test('a temporary marker fails closed for every version', () async {
      for (final version in [11, 16]) {
        if (version == 11) {
          createV11();
        } else {
          createV16();
        }
        coordination.createSync(recursive: true);
        File('${coordination.path}/split-v1.json.tmp')
            .writeAsStringSync('{"version": 2');
        expect(
          await captureFailure(),
          unproven(LegacyLabelsUnprovenReason.markerUnreadable),
        );
        File('${coordination.path}/split-v1.json.tmp').deleteSync();
        legacy.deleteSync();
      }
    });

    test('versions 12..16 require a published importing marker', () async {
      createV16();
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerMissing),
      );
      await publishMarker(state: 'retiring', version: 3);
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerNotImporting),
      );
      File('${coordination.path}/split-v1.json').writeAsStringSync('{oops');
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerUnreadable),
      );
    });

    test('versions 12..16 accept an established importing marker', () async {
      for (final version in [12, 13, 14, 15, 16]) {
        createV16(
          version: version,
          rows: [
            ['note', 'plain-placeholder-reference', 'address'],
          ],
        );
        await publishMarker();
        final snapshot = await captureSnapshot();
        expect(snapshot.count, 1);
        legacy.deleteSync();
      }
    });

    test('an initial-fresh marker with rows is contradictory', () async {
      createV16(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      await publishMarker(initialFresh: true, origins: {'labels': 'fresh'});
      expect(
        await captureFailure(),
        unproven(LegacyLabelsUnprovenReason.markerContradiction),
      );
    });

    test('an initial-fresh marker with no rows is consistent', () async {
      createV16();
      await publishMarker(initialFresh: true, origins: {'labels': 'fresh'});
      final snapshot = await captureSnapshot();
      expect(snapshot.isEmpty, isTrue);
      expect(snapshot.bytes, isEmpty);
    });

    test(
      'a marker that does not establish the source is contradictory',
      () async {
        createV16(version: 12);
        await publishMarker(
          initialFresh: true,
          sourceEstablished: false,
          origins: {'labels': 'fresh'},
        );
        expect(
          await captureFailure(),
          unproven(LegacyLabelsUnprovenReason.markerContradiction),
        );
      },
    );
  });

  group('representable rows', () {
    test('every legacy type survives the import path exactly', () async {
      createV11(
        rows: [
          ['transaction note', _txid, 'tx'],
          ['address note', 'plain-placeholder-reference', 'address'],
          ['pubkey note', 'bb' * 33, 'pubkey'],
          ['input note', '$_txid:0', 'input'],
          ['output note', '$_txid:1', 'output'],
          ['', 'empty-label-reference', 'address'],
        ],
      );
      final snapshot = await captureSnapshot();
      expect(snapshot.count, 6);
      expect(snapshot.annotations.map((annotation) => annotation.type), [
        LabelType.address,
        LabelType.address,
        LabelType.input,
        LabelType.output,
        LabelType.publicKey,
        LabelType.transaction,
      ]);
      final codec = Bip329LabelsCodec();
      final decoded = codec.decode(utf8.decode(snapshot.bytes));
      expect(decoded.frozen, isEmpty);
      expect(
        decoded.labels
            .map((label) => (label.type, label.label, label.reference))
            .toList(),
        snapshot.annotations
            .map(
              (annotation) =>
                  (annotation.type, annotation.label, annotation.reference),
            )
            .toList(),
      );
      for (final label in decoded.labels) {
        expect(label.origin, isNull);
        expect(
          LabelEntity(
            id: 0,
            type: label.type,
            label: label.label,
            reference: label.reference,
          ).label,
          label.label,
        );
      }
    });

    test('non-ASCII annotations survive byte-exactly', () async {
      createV11(
        rows: [
          ['café ☕', 'unicode-placeholder-reference', 'address'],
          ['🔒 note', 'emoji-placeholder-reference', 'address'],
        ],
      );
      final snapshot = await captureSnapshot();
      final document = utf8.decode(snapshot.bytes);
      expect(document, contains('café ☕'));
      expect(document, contains('🔒 note'));
      final decoded = Bip329LabelsCodec().decode(document);
      expect(decoded.frozen, isEmpty);
      expect(
        decoded.labels
            .map((label) => (label.type, label.label, label.reference))
            .toList(),
        snapshot.annotations
            .map(
              (annotation) =>
                  (annotation.type, annotation.label, annotation.reference),
            )
            .toList(),
      );
    });

    test('origin and spendable are never part of the projection', () async {
      createSource(
        version: 11,
        columns: v11Columns,
        rows: [
          ['spent note', _txid, 'tx', _origin, 0],
        ],
        insertColumns: const ['label', 'ref', 'type', 'origin', 'spendable'],
      );
      final snapshot = await captureSnapshot();
      final document = utf8.decode(snapshot.bytes);
      expect(document, isNot(contains('origin')));
      expect(document, isNot(contains('spendable')));
      expect(document, isNot(contains('00000000')));
      final record = jsonDecode(document) as Map<String, dynamic>;
      expect(record.keys.toSet(), {'type', 'ref', 'label'});
      expect(record['type'], 'tx');
      expect(record['ref'], _txid);
      expect(record['label'], 'spent note');
    });

    test('a privileged system marker blocks the whole export', () async {
      for (final marker in [
        'swaps',
        'auto-swap',
        'payjoin',
        'self-spend',
        'exchange_buy',
        'exchange_sell',
      ]) {
        createV11(
          rows: [
            ['fine', 'plain-placeholder-reference', 'address'],
            [marker, 'another-placeholder-reference', 'address'],
          ],
        );
        expect(
          await captureFailure(),
          isA<LegacyLabelsNotRepresentableFailure>(),
        );
        legacy.deleteSync();
      }
    });

    test('a label the importer would normalize blocks the export', () async {
      for (final label in [
        ' leading space',
        'trailing space ',
        'x' * 51,
        'control\u0001char',
        'bell\u0007',
        'delete\u007f',
        'tab\there',
        'line\nbreak',
      ]) {
        createV11(
          rows: [
            [label, 'plain-placeholder-reference', 'address'],
          ],
        );
        expect(
          await captureFailure(),
          isA<LegacyLabelsNotRepresentableFailure>(),
          reason: 'label $label',
        );
        legacy.deleteSync();
      }
    });

    test('a reference the import would reject blocks the export', () async {
      final cases = [
        // Invalid for its declared type.
        const ['note', 'not-a-txid', 'tx'],
        const ['note', _txid, 'input'],
        const ['note', '$_txid:notanindex', 'output'],
        const ['note', '$_txid:-1', 'output'],
        const ['note', 'zz', 'pubkey'],
        const ['note', 'not-an-xpub', 'xpub'],
        // Empty, padded or control-bearing references.
        const ['note', '', 'address'],
        const ['note', ' padded ', 'address'],
        const ['note', 'ctrl\u0001', 'address'],
      ];
      for (final row in cases) {
        createV11(rows: [row]);
        expect(
          await captureFailure(),
          isA<LegacyLabelsNotRepresentableFailure>(),
          reason: 'row $row',
        );
        legacy.deleteSync();
      }
    });

    test('an unknown stored type blocks the export', () async {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'bogus'],
        ],
      );
      expect(
        await captureFailure(),
        isA<LegacyLabelsNotRepresentableFailure>(),
      );
    });

    test('a duplicate label/reference pair blocks the export', () async {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      expect(
        await captureFailure(),
        isA<LegacyLabelsNotRepresentableFailure>(),
      );
      legacy.deleteSync();
      // Same key under another type also collides on import.
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
          ['note', 'plain-placeholder-reference', 'pubkey'],
        ],
      );
      expect(
        await captureFailure(),
        isA<LegacyLabelsNotRepresentableFailure>(),
      );
    });
  });

  group('bounds', () {
    test(
      'more rows than the bound fail closed',
      timeout: const Timeout(Duration(minutes: 3)),
      () async {
        createV11(
          rows: [
            for (var index = 0; index <= 10000; index++)
              ['note', 'reference-$index', 'address'],
          ],
        );
        expect(
          await captureFailure(),
          isA<LegacyLabelsBoundsFailure>()
              .having(
                (failure) => failure.bound,
                'bound',
                LegacyLabelsBound.rows,
              )
              .having(
                (failure) => failure.limit,
                'limit',
                LegacyLabelsRescue.maxRows,
              ),
        );
      },
    );

    test(
      'an oversized reference fails closed',
      timeout: const Timeout(Duration(minutes: 3)),
      () async {
        createV11(
          rows: [
            [
              'note',
              'r' * (LegacyLabelsRescue.maxReferenceBytes + 1),
              'address',
            ],
          ],
        );
        expect(
          await captureFailure(),
          isA<LegacyLabelsBoundsFailure>()
              .having(
                (failure) => failure.bound,
                'bound',
                LegacyLabelsBound.reference,
              )
              .having(
                (failure) => failure.limit,
                'limit',
                LegacyLabelsRescue.maxReferenceBytes,
              ),
        );
      },
    );

    test(
      'an oversized multi-byte label fails closed',
      timeout: const Timeout(Duration(minutes: 3)),
      () async {
        // 150 characters, 300 UTF-8 bytes: outside the octet bound, so the
        // stored byte count decides.
        createV11(
          rows: [
            ['é' * 150, 'plain-placeholder-reference', 'address'],
          ],
        );
        expect(
          await captureFailure(),
          isA<LegacyLabelsBoundsFailure>()
              .having(
                (failure) => failure.bound,
                'bound',
                LegacyLabelsBound.label,
              )
              .having(
                (failure) => failure.limit,
                'limit',
                LegacyLabelsRescue.maxLabelBytes,
              ),
        );
      },
    );

    test(
      'a document above the import limit fails closed',
      timeout: const Timeout(Duration(minutes: 3)),
      () async {
        createV11(
          rows: [
            for (var index = 0; index < 5000; index++)
              [
                'x' * 50,
                '${index.toString().padLeft(6, '0')}${'r' * 150}',
                'address',
              ],
          ],
        );
        expect(
          await captureFailure(),
          isA<LegacyLabelsBoundsFailure>()
              .having(
                (failure) => failure.bound,
                'bound',
                LegacyLabelsBound.document,
              )
              .having(
                (failure) => failure.limit,
                'limit',
                LegacyLabelsRescue.maxDocumentBytes,
              ),
        );
      },
    );
  });

  group('bounded projection', () {
    Matcher boundsFailure(LegacyLabelsBound bound, int limit) =>
        isA<LegacyLabelsBoundsExceeded>()
            .having((failure) => failure.bound, 'bound', bound)
            .having((failure) => failure.limit, 'limit', limit);

    Matcher malformedTable() => isA<LegacyLabelsSourceRejected>().having(
      (rejection) => rejection.problem,
      'problem',
      LegacyLabelsSourceProblem.malformedTable,
    );

    /// The last statement reading the `labels` table: the bounds guard that
    /// runs before the sorted select.
    String guardStatement(List<String> statements) => statements.lastWhere(
      (statement) => statement.toUpperCase().contains('FROM LABELS'),
    );

    test('an oversized label is refused before the sorted select runs', () {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
          [
            'y' * (LegacyLabelsRescue.maxLabelBytes * 1000),
            'second-placeholder-reference',
            'address',
          ],
        ],
      );
      final statements = <String>[];
      final reader = LegacyLabelsSourceReader(
        statementObserver: statements.add,
      );
      expect(
        () => reader.read(legacy),
        throwsA(
          boundsFailure(
            LegacyLabelsBound.label,
            LegacyLabelsRescue.maxLabelBytes,
          ),
        ),
      );
      // The refused read never reached the statement that sorts and copies
      // every value.
      expect(
        statements.where((statement) => statement.contains('ORDER BY')),
        isEmpty,
      );
      expect(
        statements.where(
          (statement) => statement.toUpperCase().contains('FROM LABELS'),
        ),
        isNotEmpty,
      );
    });

    test('a mistyped label is refused before the sorted select runs', () {
      // TEXT affinity stores a BLOB unchanged, which the projection cannot
      // read as text.
      createV11(
        rows: [
          [
            Uint8List.fromList([1, 2, 3]),
            'plain-placeholder-reference',
            'address',
          ],
        ],
      );
      final statements = <String>[];
      final reader = LegacyLabelsSourceReader(
        statementObserver: statements.add,
      );
      expect(() => reader.read(legacy), throwsA(malformedTable()));
      expect(
        statements.where((statement) => statement.contains('ORDER BY')),
        isEmpty,
      );
    });

    test(
      'a NUL-truncated prefix with a large tail is refused before the sorted '
      'select runs',
      () {
        // SQLite's `length()` stops at the embedded NUL and reports two
        // characters for the whole value, so a guard that counted characters
        // would run the sorted select over the entire tail. Only the stored
        // octet count sees it, and reading that count copies nothing.
        createV11(
          rows: [
            [
              'ok\u0000${'y' * (LegacyLabelsRescue.maxLabelBytes * 1000)}',
              'plain-placeholder-reference',
              'address',
            ],
          ],
        );
        final statements = <String>[];
        final reader = LegacyLabelsSourceReader(
          statementObserver: statements.add,
        );
        Object? thrown;
        try {
          reader.read(legacy);
        } on Object catch (error) {
          thrown = error;
        }
        expect(
          statements.where((statement) => statement.contains('ORDER BY')),
          isEmpty,
        );
        // The refusal counted bytes on the stored value; converting it to a
        // BLOB first would have copied the whole tail before comparing.
        expect(guardStatement(statements), isNot(contains('CAST')));
        expect(
          thrown,
          boundsFailure(
            LegacyLabelsBound.label,
            LegacyLabelsRescue.maxLabelBytes,
          ),
        );
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test('a type tag longer than any supported tag is refused before the '
        'sorted select runs', () {
      // No supported annotation kind is named by a tag this long, so the table
      // is not the one this reader understands. The guard must decide that
      // from the tag's byte count alone, before the sorted select materializes
      // a value that `_types` would never match.
      createV11(
        rows: [
          [
            'note',
            'plain-placeholder-reference',
            't' * (LegacyLabelsSourceReader.maxTypeBytes + 1),
          ],
        ],
      );
      final statements = <String>[];
      final reader = LegacyLabelsSourceReader(
        statementObserver: statements.add,
      );
      Object? thrown;
      try {
        reader.read(legacy);
      } on Object catch (error) {
        thrown = error;
      }
      expect(
        statements.where((statement) => statement.contains('ORDER BY')),
        isEmpty,
      );
      expect(thrown, malformedTable());
    });

    test('the type bound is the longest supported tag', () {
      // Derived from the projection table, so it only moves when a longer tag
      // becomes supported. `address` is that longest tag today; the test above
      // pins one byte past it as refused.
      expect(
        LegacyLabelsSourceReader.maxTypeBytes,
        utf8.encode('address').length,
      );
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      final read = LegacyLabelsSourceReader().read(legacy);
      expect(read.annotations.single.type, LabelType.address);
    });

    test('a valid multi-byte label at its widest is read unchanged', () {
      // 50 UTF-16 code units of a three-byte character: the most bytes a
      // representable label can occupy (150), still inside the 200-byte bound.
      final label = '☕' * 50;
      expect(utf8.encode(label), hasLength(150));
      createV11(
        rows: [
          [label, 'plain-placeholder-reference', 'address'],
        ],
      );
      final statements = <String>[];
      final read = LegacyLabelsSourceReader(statementObserver: statements.add)
          .read(legacy);
      expect(read.annotations.single.label, label);
      expect(
        statements.where((statement) => statement.contains('ORDER BY')),
        hasLength(1),
      );
    });

    test('a label within the bound still runs the sorted select', () {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      final statements = <String>[];
      final read = LegacyLabelsSourceReader(statementObserver: statements.add)
          .read(legacy);
      expect(read.annotations, hasLength(1));
      expect(
        statements.where((statement) => statement.contains('ORDER BY')),
        hasLength(1),
      );
    });
  });

  group('decoder-exact projection', () {
    /// The statement that recognizes the stored prefix in SQLite. It is the
    /// last statement reading `labels` before the sorted select.
    String prefixGuard(List<String> statements) => statements.lastWhere(
      (statement) => statement.contains('hex(substr(label, 1, 1))'),
    );

    int statementIndex(List<String> statements, String needle) =>
        statements.indexWhere((statement) => statement.contains(needle));

    test('a leading U+FEFF label is refused before the sorted select', () {
      // The locked sqlite3 3.9.1 reads every TEXT value through Dart's
      // `utf8.decode`, which drops a leading byte-order mark. This one-code-
      // point label would otherwise reach the projection as the empty string
      // and pass the representability checks, so the export would lose it.
      createV11(
        rows: [
          ['\uFEFF', 'plain-placeholder-reference', 'address'],
        ],
      );
      final statements = <String>[];
      final reader = LegacyLabelsSourceReader(
        statementObserver: statements.add,
      );
      expect(
        () => reader.read(legacy),
        throwsA(isA<LegacyLabelsNotRepresentable>()),
      );
      expect(
        statements.where((statement) => statement.contains('ORDER BY')),
        isEmpty,
      );
      final guard = prefixGuard(statements);
      // The guard projects the constant only: no stored value reaches a Dart
      // string before the refusal.
      expect(guard, startsWith('SELECT 1 AS leading_bom FROM labels'));
      expect(
        statementIndex(statements, 'octet_length(label)'),
        lessThan(statements.lastIndexOf(guard)),
      );
    });

    test('a leading U+FEFF in any projected column fails the capture', () async {
      // Each row would pass the byte bounds and, after the decoder dropped the
      // prefix, the representability checks: the shortened value would be
      // exported as if it were exact.
      final cases = [
        const ['\uFEFFnote', 'plain-placeholder-reference', 'address'],
        const ['\uFEFF', 'plain-placeholder-reference', 'address'],
        const ['note', '\uFEFFplain-placeholder-reference', 'address'],
        // `\uFEFFtx` stays inside the type bound and decodes to `tx`.
        const ['note', _txid, '\uFEFFtx'],
      ];
      for (final row in cases) {
        createV11(rows: [row]);
        expect(
          await captureFailure(),
          isA<LegacyLabelsNotRepresentableFailure>(),
          reason: 'row $row',
        );
        legacy.deleteSync();
      }
    });

    test(
      'a U+FEFF after the first code point is preserved, not refused',
      () async {
        // Only a leading byte-order mark is dropped by the locked decoder. This
        // value reaches the importer unchanged, so refusing it would be a
        // speculative narrowing.
        const label = 'no\uFEFFte';
        createV11(
          rows: [
            [label, 'plain-placeholder-reference', 'address'],
          ],
        );
        final snapshot = await captureSnapshot();
        expect(snapshot.annotations.single.label, label);
      },
    );

    test('a trailing U+FEFF is still refused as not import-exact', () async {
      // The decoder preserves this one, but the importer trims it. The guard
      // covers only what decoding drops; the existing sanitizer comparison
      // keeps refusing the rest.
      createV11(
        rows: [
          ['note\uFEFF', 'plain-placeholder-reference', 'address'],
        ],
      );
      expect(
        await captureFailure(),
        isA<LegacyLabelsNotRepresentableFailure>(),
      );
    });

    test('a normal label runs the guard and the sorted select once', () async {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      final statements = <String>[];
      final read = LegacyLabelsSourceReader(statementObserver: statements.add)
          .read(legacy);
      expect(read.annotations.single.label, 'note');
      final sizeProbe = statementIndex(statements, 'octet_length(label)');
      final guard = statements.indexOf(prefixGuard(statements));
      final sorted = statementIndex(statements, 'ORDER BY');
      expect(sizeProbe, greaterThanOrEqualTo(0));
      expect(sizeProbe, lessThan(guard));
      expect(guard, lessThan(sorted));
    });
  });

  group('projection', () {
    test('a successful empty select is the only empty result', () async {
      createV11();
      final snapshot = await captureSnapshot();
      expect(snapshot.isEmpty, isTrue);
      expect(snapshot.count, 0);
      expect(snapshot.bytes, isEmpty);
      expect(snapshot.annotations, isEmpty);
    });

    test('the document is deterministic and import-exact', () async {
      final rows = [
        ['second note', '$_txid:1', 'output'],
        ['first note', _txid, 'tx'],
        ['address note', 'plain-placeholder-reference', 'address'],
      ];
      createV11(rows: rows);
      final first = await captureSnapshot();
      final second = await captureSnapshot();
      expect(first.bytes, second.bytes);
      expect(first.annotations, [
        const LegacyLabelAnnotation(
          type: LabelType.address,
          reference: 'plain-placeholder-reference',
          label: 'address note',
        ),
        const LegacyLabelAnnotation(
          type: LabelType.output,
          reference: '$_txid:1',
          label: 'second note',
        ),
        const LegacyLabelAnnotation(
          type: LabelType.transaction,
          reference: _txid,
          label: 'first note',
        ),
      ]);
      final lines = const LineSplitter().convert(utf8.decode(first.bytes));
      expect(lines.length, 3);
      for (final line in lines) {
        final record = jsonDecode(line) as Map<String, dynamic>;
        expect(record.keys.toSet(), {'type', 'ref', 'label'});
      }
    });

    test('reading leaves the main file and an open WAL unchanged', () async {
      final writer = sqlite3.open(legacy.path);
      writer.execute('PRAGMA journal_mode = WAL');
      writer.execute('CREATE TABLE labels ($v11Columns)');
      writer.execute('INSERT INTO labels (label, ref, type) VALUES (?, ?, ?)', [
        'wal note',
        'wal-placeholder-reference',
        'address',
      ]);
      writer.userVersion = 11;
      final wal = File('${legacy.path}-wal');
      final mainBefore = legacy.readAsBytesSync();
      final walBefore = wal.existsSync() ? wal.readAsBytesSync() : null;
      try {
        final snapshot = await captureSnapshot();
        expect(snapshot.count, 1);
        expect(legacy.readAsBytesSync(), mainBefore);
        if (walBefore == null) {
          expect(wal.existsSync(), isFalse);
        } else {
          expect(wal.readAsBytesSync(), walBefore);
        }
        // The reader may create the `-shm` index while its read-only
        // connection is open: that is SQLite coordination for the read, not a
        // data change. It is present here because the writer holds it too, and
        // it disappears with the last connection (next test).
      } finally {
        writer.close();
      }
    });

    test('a read leaves only SQLite\'s WAL index behind', () async {
      final writer = sqlite3.open(legacy.path);
      writer.execute('PRAGMA journal_mode = WAL');
      writer.execute('CREATE TABLE labels ($v11Columns)');
      writer.execute('INSERT INTO labels (label, ref, type) VALUES (?, ?, ?)', [
        'wal note',
        'wal-placeholder-reference',
        'address',
      ]);
      writer.userVersion = 11;
      writer.close();
      final wal = File('${legacy.path}-wal');
      final mainBefore = legacy.readAsBytesSync();
      expect(wal.existsSync(), isFalse);
      expect(File('${legacy.path}-shm').existsSync(), isFalse);

      final snapshot = await captureSnapshot();

      expect(snapshot.count, 1);
      // The source file is byte-identical: nothing was migrated, checkpointed
      // or written.
      expect(legacy.readAsBytesSync(), mainBefore);
      // A read-only connection to a WAL-mode database creates the shared
      // memory index and an empty WAL, and leaves them behind. Neither
      // carries user data, and SQLite rebuilds both on the next open.
      expect(File('${legacy.path}-shm').existsSync(), isTrue);
      expect(wal.existsSync(), isTrue);
      expect(wal.lengthSync(), 0);

      // A second read is unaffected by those sidecars.
      final second = await captureSnapshot();
      expect(second.bytes, snapshot.bytes);
      expect(legacy.readAsBytesSync(), mainBefore);
    });

    test('a version-11 source is not migrated by the read', () async {
      createV11(
        rows: [
          ['note', 'plain-placeholder-reference', 'address'],
        ],
      );
      final before = legacy.readAsBytesSync();
      await captureSnapshot();
      expect(legacy.readAsBytesSync(), before);
      final database = sqlite3.open(legacy.path, mode: OpenMode.readOnly);
      try {
        expect(database.userVersion, 11);
        final columns = database
            .select("SELECT name FROM pragma_table_info('labels')")
            .map((row) => row['name'] as String)
            .toSet();
        expect(columns, {'label', 'ref', 'type', 'origin', 'spendable'});
      } finally {
        database.close();
      }
    });
  });
}
