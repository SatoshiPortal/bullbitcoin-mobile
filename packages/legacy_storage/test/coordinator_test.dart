import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/dart_executable.dart';
import 'support/coordinator_fixture.dart';

final class _FailingOwner extends FixtureOwner {
  final bool failReceipt;

  _FailingOwner(super.ownerId, super.file, {required this.failReceipt});

  @override
  Future<Result<PreparedOwner, LegacyImportFailure>> prepare(
    ExclusiveAdmission admission,
    OwnerOrigin origin,
  ) async {
    final result = await super.prepare(admission, origin);
    return switch (result) {
      Ok(:final value) => Ok(_FailingPrepared(value, failReceipt)),
      Err(:final failure) => Err(failure),
    };
  }
}

final class _FailingPrepared implements PreparedOwner {
  final PreparedOwner inner;
  final bool failReceipt;

  _FailingPrepared(this.inner, this.failReceipt);

  @override
  Future<Result<void, LegacyImportFailure>> importLegacy(LegacySource source) =>
      inner.importLegacy(source);

  @override
  Future<Result<void, LegacyImportFailure>> initializeFresh() =>
      inner.initializeFresh();

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> receipt() async =>
      failReceipt ? const Ok(OwnerReadiness.pending) : inner.receipt();

  @override
  Future<Result<void, LegacyImportFailure>> close() async {
    final result = await inner.close();
    return failReceipt ? result : const Err(LegacyImportUnavailable());
  }
}

void main() {
  late Directory directory;
  setUp(
    () async => directory = await Directory.systemTemp.createTemp('cutover-'),
  );
  tearDown(() => directory.delete(recursive: true));

  Future<RuntimeAdmission> prepare({bool later = false}) async {
    final result = await fixtureCutover(directory, later: later).prepare();
    expect(result, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
    return (result as Ok<RuntimeAdmission, LegacyImportFailure>).value;
  }

  test(
    'progress describes fresh admission and omits owners on fast path',
    () async {
      final events = <StorageCutoverProgress>[];
      final result = await fixtureCutover(directory)
          .prepare(observer: events.add);
      expect(result, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
      expect(events.map((event) => event.runtimeType), [
        StorageCutoverStarted,
        StorageCutoverOwnerStarted,
        StorageCutoverOwnerAdmitted,
        StorageCutoverCompleted,
      ]);
      final started = events.first as StorageCutoverStarted;
      expect(started.ownerIds, ['pilot']);
      expect(started.admittedOwnerIds, isEmpty);
      expect(
        () => started.admittedOwnerIds.add('other'),
        throwsUnsupportedError,
      );
      expect(() => started.ownerIds.add('other'), throwsUnsupportedError);
      expect(started.legacyPresent, isFalse);
      final admitted = events[2] as StorageCutoverOwnerAdmitted;
      expect(admitted.ownerId, 'pilot');
      expect(admitted.origin, OwnerOrigin.fresh);
      await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
      events.clear();
      final fast = await fixtureCutover(directory)
          .prepare(observer: events.add);
      expect(fast, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
      expect(events, isEmpty);
      await (fast as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
    },
  );

  test('observer exceptions do not interrupt admission', () async {
    final result = await fixtureCutover(directory)
        .prepare(observer: (_) => throw StateError('observer'));
    expect(result, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
    await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
  });

  test('marker failure is attributed before the started event', () async {
    final events = <StorageCutoverProgress>[];
    final result = await fixtureCutover(
      directory,
      durableStep: (step) async {
        if (step == 'marker') throw const FileSystemException('interrupted');
      },
    ).prepare(observer: events.add);
    expect(result, isA<Err>());
    expect(events.whereType<StorageCutoverStarted>(), isEmpty);
    expect(
      events.whereType<StorageCutoverFailed>().single.stage,
      StorageCutoverFailureStage.cutover,
    );
  });

  test('busy fallback does not report owner progress', () async {
    final first = await fixtureCutover(directory).prepare();
    final lease = (first as Ok<RuntimeAdmission, LegacyImportFailure>).value;
    try {
      final events = <StorageCutoverProgress>[];
      final result = await fixtureCutover(
        directory,
        later: true,
      ).prepare(timeout: Duration.zero, observer: events.add);
      expect(result, isA<Err>());
      expect(events.single, isA<StorageCutoverFailed>());
      expect(
        (events.single as StorageCutoverFailed).stage,
        StorageCutoverFailureStage.lock,
      );
    } finally {
      await lease.close();
    }
  });

  for (final stage in [
    'marker-owner-pilot-flushed',
    'marker-owner-pilot-renamed',
  ]) {
    test(
      'publication failure at $stage does not report owner admitted',
      () async {
        final events = <StorageCutoverProgress>[];
        final result = await fixtureCutover(
          directory,
          durableStep: (step) async {
            if (step == stage) throw const FileSystemException('interrupted');
          },
        ).prepare(observer: events.add);
        expect(result, isA<Err>());
        expect(events.whereType<StorageCutoverOwnerStarted>(), hasLength(1));
        expect(events.whereType<StorageCutoverOwnerAdmitted>(), isEmpty);
        expect(events.whereType<StorageCutoverCompleted>(), isEmpty);
        expect(events.last, isA<StorageCutoverFailed>());
      },
    );
  }

  for (final failReceipt in [true, false]) {
    test(
      'owner ${failReceipt ? 'receipt' : 'close'} failure is not admitted',
      () async {
        final owner = _FailingOwner(
          'pilot',
          File('${directory.path}/pilot.sqlite'),
          failReceipt: failReceipt,
        );
        final events = <StorageCutoverProgress>[];
        final result = await fixtureCutover(
          directory,
          participants: [owner],
        ).prepare(observer: events.add);
        expect(result, isA<Err>());
        expect(events.whereType<StorageCutoverOwnerAdmitted>(), isEmpty);
        expect(events.whereType<StorageCutoverCompleted>(), isEmpty);
        expect((events.last as StorageCutoverFailed).ownerId, 'pilot');
      },
    );
  }

  test('interruption never reports an unpublished owner as admitted', () async {
    final events = <StorageCutoverProgress>[];
    final interrupted = await fixtureCutover(
      directory,
      durableStep: (step) async {
        if (step == 'owner-pilot') {
          throw const FileSystemException('fixture interruption');
        }
      },
    ).prepare(observer: events.add);
    expect(interrupted, isA<Err>());
    expect(events.whereType<StorageCutoverOwnerStarted>(), hasLength(1));
    expect(events.whereType<StorageCutoverOwnerAdmitted>(), isEmpty);
    expect(events.last, isA<StorageCutoverFailed>());
    expect(events.whereType<StorageCutoverCompleted>(), isEmpty);
  });

  test('resume reports skipped owner and imported later owner', () async {
    final first = await fixtureCutover(directory).prepare();
    await (first as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
    final events = <StorageCutoverProgress>[];
    final resumed = await fixtureCutover(
      directory,
      later: true,
    ).prepare(observer: events.add);
    expect(resumed, isA<Ok>());
    expect((events.first as StorageCutoverStarted).admittedOwnerIds, {'pilot'});
    expect(
      events.whereType<StorageCutoverOwnerSkippedAdmitted>().single.ownerId,
      'pilot',
    );
    final admitted = events.whereType<StorageCutoverOwnerAdmitted>().single;
    expect(admitted.ownerId, 'later');
    expect(admitted.origin, OwnerOrigin.legacy);
    await (resumed as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
  });

  test(
    'resume reports noncontiguous admitted owners in manifest order',
    () async {
      final fixture = fixtureCutover(directory);
      StorageCutover cutover(List<String> ids) => StorageCutover(
        directory: fixture.directory,
        legacy: fixture.legacy,
        expectedOwners: const {'pilot', 'later', 'third'},
        participants: [
          for (final id in ids)
            FixtureOwner(id, File('${directory.path}/$id.sqlite')),
        ],
      );
      final first = await cutover(['pilot', 'third']).prepare();
      await (first as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
      final events = <StorageCutoverProgress>[];
      final result = await cutover(['pilot', 'later', 'third'])
          .prepare(observer: events.add);
      expect(result, isA<Ok>());
      expect(
        events.whereType<StorageCutoverOwnerSkippedAdmitted>().map(
          (e) => e.ownerId,
        ),
        ['pilot', 'third'],
      );
      expect(
        events.whereType<StorageCutoverOwnerAdmitted>().single.ownerId,
        'later',
      );
      expect(
        events.whereType<StorageCutoverOwnerAdmitted>().single.origin,
        OwnerOrigin.legacy,
      );
      await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
    },
  );

  test('legacy source is reported with imported origin', () async {
    final source = FixtureDatabase(
      File('${directory.path}/legacy.sqlite'),
      legacy: true,
    );
    await source.customStatement("INSERT INTO sample VALUES (7, 'legacy')");
    await source.close();
    final events = <StorageCutoverProgress>[];
    final result = await fixtureCutover(directory)
        .prepare(observer: events.add);
    expect(result, isA<Ok>());
    expect((events.first as StorageCutoverStarted).legacyPresent, isTrue);
    expect(
      events.whereType<StorageCutoverOwnerAdmitted>().single.origin,
      OwnerOrigin.legacy,
    );
    await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value.close();
  });

  test(
    'failed final admission reports a global failure, not completion',
    () async {
      final owner = BrokenInspectOwner(
        'pilot',
        File('${directory.path}/pilot.sqlite'),
      )..broken = true;
      final events = <StorageCutoverProgress>[];
      final result = await fixtureCutover(
        directory,
        participants: [owner],
      ).prepare(observer: events.add);
      expect(result, isA<Err>());
      expect(events.whereType<StorageCutoverOwnerAdmitted>(), hasLength(1));
      expect(events.whereType<StorageCutoverCompleted>(), isEmpty);
      expect((events.last as StorageCutoverFailed).ownerId, isNull);
      expect(
        (events.last as StorageCutoverFailed).stage,
        StorageCutoverFailureStage.finalAdmission,
      );
    },
  );

  test(
    'fresh pilot preserves later owner legacy writes across its future import',
    () async {
      final first = await prepare();
      final source = FixtureDatabase(
        File('${directory.path}/legacy.sqlite'),
        legacy: true,
      );
      final handle = first.track(source.close);
      await source.customStatement(
        "INSERT INTO sample VALUES (7, 'exact legacy state')",
      );
      await handle.close();
      await first.close();
      for (var attempt = 0; attempt < 2; attempt++) {
        final runtime = await prepare(later: true);
        final later = FixtureDatabase(File('${directory.path}/later.sqlite'));
        final owned = runtime.track(later.close);
        final rows = await later.customSelect('SELECT * FROM sample').get();
        expect(rows.single.data, {'id': 7, 'data': 'exact legacy state'});
        expect(
          await hasLegacyImportReceipt(later, 'split-v1/later'),
          isA<Ok<bool, LegacyImportFailure>>().having(
            (v) => v.value,
            'receipt',
            true,
          ),
        );
        expect(
          await hasLegacyImportReceipt(later, 'fresh-v1/later'),
          isA<Ok<bool, LegacyImportFailure>>().having(
            (v) => v.value,
            'receipt',
            false,
          ),
        );
        await owned.close();
        await runtime.close();
      }
    },
  );

  test(
    'committed destination mutations survive repeated preparation',
    () async {
      final first = await prepare();
      final db = FixtureDatabase(File('${directory.path}/pilot.sqlite'));
      final handle = first.track(db.close);
      await db.customStatement("UPDATE sample SET data = 'changed'");
      await handle.close();
      await first.close();
      for (var i = 0; i < 2; i++) {
        final runtime = await prepare();
        final check = FixtureDatabase(File('${directory.path}/pilot.sqlite'));
        final owned = runtime.track(check.close);
        expect(
          (await check.customSelect('SELECT data FROM sample').getSingle())
              .read<String>('data'),
          'changed',
        );
        await owned.close();
        await runtime.close();
      }
    },
  );

  test(
    'an admitted owner cannot be recreated from stale legacy data',
    () async {
      final source = File('${directory.path}/legacy.sqlite');
      final legacy = FixtureDatabase(source, legacy: true);
      await legacy.customStatement(
        "INSERT INTO sample VALUES (1, 'stale legacy data')",
      );
      await legacy.close();
      await (await prepare()).close();
      final file = File('${directory.path}/pilot.sqlite');
      final database = FixtureDatabase(file);
      await database.customStatement(
        "UPDATE sample SET data = 'live owner data'",
      );
      await database.close();
      final before = await source.readAsBytes();
      await file.delete();

      final foreground = await fixtureCutover(directory).prepare();
      if (foreground case Ok(:final value)) await value.close();
      expect(
        foreground,
        isA<Err<RuntimeAdmission, LegacyImportFailure>>().having(
          (result) => result.failure,
          'admission after owner loss',
          isA<LegacyOwnerFailure>()
              .having((f) => f.ownerId, 'ownerId', 'pilot')
              .having(
                (f) => f.cause,
                'cause',
                LegacyOwnerFailureCause.missingAfterAdmission,
              ),
        ),
      );
      expect(file.existsSync(), isFalse);
      expect(await source.readAsBytes(), before);
      final background = await fixtureCutover(directory).admit();
      expect(
        background,
        isA<Err<RuntimeAdmission, LegacyImportFailure>>().having(
          (result) => result.failure,
          'headless admission after owner loss',
          isA<LegacyOwnerFailure>().having(
            (f) => f.cause,
            'cause',
            LegacyOwnerFailureCause.missingAfterAdmission,
          ),
        ),
      );
    },
  );

  test(
    'established missing source and orphan sidecars never create a source',
    () async {
      await (await prepare()).close();
      await File('${directory.path}/legacy.sqlite').delete();
      expect(await fixtureCutover(directory).prepare(), isA<Err>());
      expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
    },
  );

  test('a prepared store admits another runtime in the same isolate', () async {
    final first = await prepare();
    try {
      final next = await fixtureCutover(directory)
          .prepare(timeout: Duration.zero);
      if (next case Ok(:final value)) await value.close();
      expect(next, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
    } finally {
      await first.close();
    }
  });

  test(
    'foreground can prepare while a background isolate is admitted',
    () async {
      final background = await prepare();
      final path = directory.path;
      try {
        final (ready, pending) = await Isolate.run(() async {
          final directory = Directory(path);
          final foreground = await fixtureCutover(directory)
              .prepare(timeout: Duration.zero);
          if (foreground case Ok(:final value)) await value.close();
          final later = await fixtureCutover(
            directory,
            later: true,
          ).prepare(timeout: Duration.zero);
          if (later case Ok(:final value)) await value.close();
          return (
            foreground is Ok<RuntimeAdmission, LegacyImportFailure>,
            later is Err<RuntimeAdmission, LegacyImportFailure>,
          );
        });
        expect(ready, isTrue);
        expect(pending, isTrue);
      } finally {
        await background.close();
      }
    },
  );

  test(
    'first verified receipt can be resumed before owner admission',
    () async {
      final interrupted = await fixtureCutover(
        directory,
        durableStep: (step) async {
          if (step == 'owner-pilot') {
            throw const FileSystemException('fixture interruption');
          }
        },
      ).prepare();
      expect(interrupted, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
      expect(File('${directory.path}/pilot.sqlite').existsSync(), isTrue);
      final notYetAdmitted = await fixtureCutover(directory).admit();
      if (notYetAdmitted case Ok(:final value)) await value.close();
      expect(
        notYetAdmitted,
        isA<Err<RuntimeAdmission, LegacyImportFailure>>().having(
          (result) => result.failure,
          'background requires published milestone',
          isA<LegacyImportDeferred>(),
        ),
      );
      await (await prepare()).close();
      final admitted = await fixtureCutover(directory).admit();
      expect(admitted, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
      if (admitted case Ok(:final value)) await value.close();
    },
  );

  test('new source with orphan WAL is not interpreted as fresh', () async {
    await File('${directory.path}/legacy.sqlite-wal').writeAsString('orphan');
    expect(await fixtureCutover(directory).prepare(), isA<Err>());
    expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
  });

  group('source provenance', () {
    StorageCutover cutoverWith(List<LegacyImportParticipant> participants) {
      final fixture = fixtureCutover(directory);
      return StorageCutover(
        directory: fixture.directory,
        legacy: fixture.legacy,
        expectedOwners: fixture.expectedOwners,
        participants: participants,
      );
    }

    test('a refusal precedes the first marker and creates nothing', () async {
      final owner = ProvenanceOwner(
        'pilot',
        File('${directory.path}/pilot.sqlite'),
        verdict: const Err(LegacyImportVerificationFailed()),
      );
      final result = await cutoverWith([owner]).prepare();
      expect(
        result,
        isA<Err<RuntimeAdmission, LegacyImportFailure>>().having(
          (err) => err.failure,
          'failure',
          isA<LegacyImportVerificationFailed>(),
        ),
      );
      expect(owner.asked, [false]);
      expect(
        File('${directory.path}/coordination/split-v1.json').existsSync(),
        isFalse,
      );
      expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
      expect(File('${directory.path}/pilot.sqlite').existsSync(), isFalse);
    });

    test('an existing legacy database is reported as present', () async {
      final legacy = FixtureDatabase(
        File('${directory.path}/legacy.sqlite'),
        legacy: true,
      );
      await legacy.customStatement('SELECT 1');
      await legacy.close();
      final owner = ProvenanceOwner(
        'pilot',
        File('${directory.path}/pilot.sqlite'),
      );
      await (await cutoverWith([owner]).prepare()
              as Ok<RuntimeAdmission, LegacyImportFailure>)
          .value
          .close();
      expect(owner.asked, [true, true]);
    });

    test(
      'a marker published before the owner joined is checked before its import',
      () async {
        await (await prepare()).close();
        final marker = File('${directory.path}/coordination/split-v1.json');
        final before = await marker.readAsString();
        final later = ProvenanceOwner(
          'later',
          File('${directory.path}/later.sqlite'),
          verdict: const Err(LegacyImportVerificationFailed()),
        );
        final blocked = await cutoverWith([
          FixtureOwner('pilot', File('${directory.path}/pilot.sqlite')),
          later,
        ]).prepare();
        expect(
          blocked,
          isA<Err<RuntimeAdmission, LegacyImportFailure>>().having(
            (err) => err.failure,
            'failure',
            isA<LegacyImportVerificationFailed>(),
          ),
        );
        // The marker was created fresh, so the legacy database cannot
        // explain residue held by the later owner.
        expect(later.asked, [false]);
        expect(File('${directory.path}/later.sqlite').existsSync(), isFalse);
        expect(await marker.readAsString(), before);

        final admitted = ProvenanceOwner(
          'later',
          File('${directory.path}/later.sqlite'),
        );
        final result = await cutoverWith([
          FixtureOwner('pilot', File('${directory.path}/pilot.sqlite')),
          admitted,
        ]).prepare();
        expect(result, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
        await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value
            .close();
        expect(admitted.asked, [false]);
        expect(File('${directory.path}/later.sqlite').existsSync(), isTrue);
      },
    );
  });

  for (final (version, initialFresh) in [(1, true), (1, false), (2, true)]) {
    test(
      'a v$version marker with initialFresh=$initialFresh checks an owner it '
      'never admitted',
      () async {
        final legacy = FixtureDatabase(
          File('${directory.path}/legacy.sqlite'),
          legacy: true,
        );
        await legacy.customStatement('SELECT 1');
        await legacy.close();
        final marker = File('${directory.path}/coordination/split-v1.json');
        await marker.parent.create();
        await marker.writeAsString(
          jsonEncode({
            'version': version,
            'protocol': 'split-v1',
            'state': 'importing',
            'sourceSchemaVersion': 16,
            'initialFresh': initialFresh,
            'sourceEstablished': true,
            'origins': {'pilot': 'legacy', 'later': 'legacy'},
            if (version == 2) 'admittedOwners': <String>[],
          }),
        );
        final later = ProvenanceOwner(
          'later',
          File('${directory.path}/later.sqlite'),
          verdict: const Err(LegacyImportVerificationFailed()),
        );
        final fixture = fixtureCutover(directory);
        final blocked = await StorageCutover(
          directory: fixture.directory,
          legacy: fixture.legacy,
          expectedOwners: fixture.expectedOwners,
          participants: [later],
        ).prepare();
        expect(
          blocked,
          isA<Err<RuntimeAdmission, LegacyImportFailure>>().having(
            (err) => err.failure,
            'failure',
            isA<LegacyImportVerificationFailed>(),
          ),
        );
        expect(later.asked, [!initialFresh]);
        expect(File('${directory.path}/later.sqlite').existsSync(), isFalse);
      },
    );
  }

  for (final initialFresh in [true, false]) {
    test(
      'an owner joining a kept marker keeps its legacy origin and imports the '
      'database that now exists (initialFresh=$initialFresh)',
      () async {
        final legacy = FixtureDatabase(
          File('${directory.path}/legacy.sqlite'),
          legacy: true,
        );
        await legacy.customStatement('SELECT 1');
        await legacy.close();
        final marker = File('${directory.path}/coordination/split-v1.json');
        await marker.parent.create();
        await marker.writeAsString(
          jsonEncode({
            'version': 2,
            'protocol': 'split-v1',
            'state': 'importing',
            'sourceSchemaVersion': 16,
            'initialFresh': initialFresh,
            'sourceEstablished': true,
            'origins': {'pilot': 'legacy', 'later': 'legacy'},
            'admittedOwners': <String>[],
          }),
        );
        final later = ProvenanceOwner(
          'later',
          File('${directory.path}/later.sqlite'),
        );
        final fixture = fixtureCutover(directory);
        final result = await StorageCutover(
          directory: fixture.directory,
          legacy: fixture.legacy,
          expectedOwners: fixture.expectedOwners,
          participants: [later],
        ).prepare();
        expect(result, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
        await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value
            .close();
        expect(later.prepared, [OwnerOrigin.legacy]);
        final published =
            jsonDecode(await marker.readAsString()) as Map<String, Object?>;
        expect(
          (published['origins'] as Map<String, Object?>)['later'],
          'legacy',
        );
      },
    );
  }

  test('unknown marker blocks background and foreground', () async {
    final marker = File('${directory.path}/coordination/split-v1.json');
    await marker.parent.create();
    await marker.writeAsString('{"version":999}');
    expect(await fixtureCutover(directory).prepare(), isA<Err>());
    expect(await fixtureCutover(directory).admit(), isA<Err>());
  });

  test('the current marker rejects a missing admission manifest', () async {
    await (await prepare()).close();
    final marker = File('${directory.path}/coordination/split-v1.json');
    final data =
        (jsonDecode(await marker.readAsString()) as Map<String, Object?>)
          ..remove('admittedOwners');
    await marker.writeAsString(jsonEncode(data));
    final result = await fixtureCutover(directory).prepare();
    if (result case Ok(:final value)) await value.close();
    expect(result, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
  });

  for (final entry in <String, Result<OwnerReadiness, LegacyImportFailure>>{
    'unavailable': const Err(LegacyImportUnavailable()),
    'verification failure': const Err(LegacyImportVerificationFailed()),
    'deferred': const Err(LegacyImportDeferred()),
    'pending': const Ok(OwnerReadiness.pending),
  }.entries) {
    final result = entry.value;
    test(
      'admission preserves inspection classification ${entry.key}',
      () async {
        await (await prepare()).close();
        final fixture = fixtureCutover(directory);
        final coordinator = StorageCutover(
          directory: fixture.directory,
          legacy: fixture.legacy,
          expectedOwners: fixture.expectedOwners,
          participants: [_InspectionOwner(directory, result)],
        );
        final admitted = await coordinator.admit();
        expect(admitted, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
        final failure =
            (admitted as Err<RuntimeAdmission, LegacyImportFailure>).failure;
        switch (result) {
          case Err(failure: final expected):
            expect(identical(failure, expected), isTrue);
          case Ok():
            expect(failure, isA<LegacyImportDeferred>());
        }
        // Failed inspection must close its shared admission.
        await (await prepare()).close();
      },
    );
  }

  test('marker write failure preserves an absent source', () async {
    final temporary = Directory(
      '${directory.path}/coordination/split-v1.json.tmp',
    );
    await temporary.create(recursive: true);
    expect(await fixtureCutover(directory).prepare(), isA<Err>());
    expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
    expect(temporary.existsSync(), isTrue);
  });

  test(
    'marker error after rename is recovered by rereading the published state',
    () async {
      final failed = fixtureCutover(
        directory,
        durableStep: (step) async {
          if (step == 'marker-initial-renamed') {
            throw const FileSystemException(
              'injected directory barrier failure',
            );
          }
        },
      );
      expect(await failed.prepare(), isA<Err>());
      expect(
        File('${directory.path}/coordination/split-v1.json').existsSync(),
        isTrue,
      );
      await (await prepare()).close();
      await (await prepare()).close();
    },
  );

  test(
    'marker cannot turn an upgrade into unestablished fresh setup',
    () async {
      final marker = File('${directory.path}/coordination/split-v1.json');
      await marker.parent.create();
      await marker.writeAsString(
        jsonEncode({
          'version': 1,
          'protocol': 'split-v1',
          'state': 'importing',
          'sourceSchemaVersion': 16,
          'initialFresh': false,
          'sourceEstablished': false,
          'origins': {'pilot': 'legacy', 'later': 'legacy'},
        }),
      );
      expect(await fixtureCutover(directory).prepare(), isA<Err>());
      expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
    },
  );

  for (final step in [
    'marker-initial-flushed',
    'marker-initial-renamed',
    'marker-established-flushed',
    'marker-established-renamed',
    'marker',
    'source-prepared',
    'source-established',
    'owner-pilot',
    'marker-owner-pilot-flushed',
    'marker-owner-pilot-renamed',
  ]) {
    test('SIGKILL after $step resumes twice without recopy', () async {
      final child = await Process.start(dartExecutable, [
        'run',
        'test/support/coordinator_child.dart',
        directory.path,
        step,
      ]);
      final errors = child.stderr.transform(utf8.decoder).join();
      try {
        final ready = await child.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .firstWhere((line) => line == 'ready:$step')
            .timeout(const Duration(seconds: 60));
        expect(ready, 'ready:$step');
        child.kill(ProcessSignal.sigkill);
        expect(await child.exitCode, -9);
      } on Exception {
        child.kill(ProcessSignal.sigkill);
        fail('Child did not reach durable step: ${await errors}');
      } finally {
        child.kill(ProcessSignal.sigkill);
        await child.exitCode;
      }
      for (var attempt = 0; attempt < 2; attempt++) {
        await (await prepare()).close();
      }
      final check = FixtureDatabase(File('${directory.path}/pilot.sqlite'));
      expect(
        (await check.customSelect('SELECT data FROM sample').getSingle())
            .read<String>('data'),
        'initial-pilot',
      );
      await check.close();
    });
  }

  group('torn first publication', () {
    File publishedMarker() =>
        File('${directory.path}/coordination/split-v1.json');
    File pendingMarker() =>
        File('${directory.path}/coordination/split-v1.json.tmp');

    Future<void> tearPending(String content) async {
      final pending = pendingMarker();
      await pending.parent.create(recursive: true);
      await pending.writeAsString(content);
    }

    for (final torn in [
      ('an empty', ''),
      ('a truncated', '{"version": 2, "protocol": "split-v1", "sourceS'),
      ('a malformed', '{"version": 2}'),
    ]) {
      test(
        '${torn.$1} unpublished marker restarts the first publication',
        () async {
          await tearPending(torn.$2);
          final admitted = await prepare();
          await admitted.close();
          expect(publishedMarker().existsSync(), isTrue);
          expect(pendingMarker().existsSync(), isFalse);
          expect(File('${directory.path}/legacy.sqlite').existsSync(), isTrue);
          expect(File('${directory.path}/pilot.sqlite').existsSync(), isTrue);
        },
      );
    }

    // Complete JSON whose only defect is the advertised format. Recovery of an
    // incomplete first write must not overwrite another version's evidence.
    for (final incompatible in [
      ('version', 4, 'split-v1'),
      ('protocol', 2, 'split-v2'),
    ]) {
      test(
        'an unsupported temporary marker ${incompatible.$1} stays refused and '
        'untouched',
        () async {
          final content = jsonEncode({
            'version': incompatible.$2,
            'protocol': incompatible.$3,
            'sourceSchemaVersion': 16,
            'state': 'importing',
            'initialFresh': true,
            'sourceEstablished': false,
            'origins': {'pilot': 'fresh', 'later': 'fresh'},
            'admittedOwners': <String>[],
          });
          await tearPending(content);
          expect(
            await fixtureCutover(directory).prepare(),
            isA<Err<RuntimeAdmission, LegacyImportFailure>>(),
          );
          expect(await pendingMarker().readAsString(), content);
          expect(publishedMarker().existsSync(), isFalse);
          expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
          expect(File('${directory.path}/pilot.sqlite').existsSync(), isFalse);
        },
      );
    }

    test(
      'an incompatible temporary marker blocks a ready published store',
      () async {
        await (await prepare()).close();
        final published = await publishedMarker().readAsString();
        final foreign = jsonEncode({
          'version': 2,
          'protocol': 'split-v2',
          'sourceSchemaVersion': 16,
          'state': 'importing',
          'initialFresh': true,
          'sourceEstablished': true,
          'origins': {'pilot': 'fresh', 'later': 'fresh'},
          'admittedOwners': <String>[],
        });
        await tearPending(foreign);
        final admitted = await fixtureCutover(directory).admit();
        if (admitted case Ok(:final value)) await value.close();
        expect(admitted, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
        expect(await pendingMarker().readAsString(), foreign);
        expect(await publishedMarker().readAsString(), published);
      },
    );

    test(
      'a publication never replaces an incompatible temporary marker',
      () async {
        final published = jsonEncode({
          'version': 2,
          'protocol': 'split-v1',
          'sourceSchemaVersion': 16,
          'state': 'importing',
          'initialFresh': true,
          'sourceEstablished': false,
          'origins': {'pilot': 'fresh', 'later': 'fresh'},
          'admittedOwners': <String>[],
        });
        await publishedMarker().parent.create(recursive: true);
        await publishedMarker().writeAsString(published);
        final foreign = jsonEncode({
          'version': 4,
          'protocol': 'split-v1',
          'sourceSchemaVersion': 16,
          'state': 'importing',
          'initialFresh': true,
          'sourceEstablished': false,
          'origins': {'pilot': 'fresh', 'later': 'fresh'},
          'admittedOwners': <String>[],
        });
        await tearPending(foreign);
        final result = await fixtureCutover(directory).prepare();
        if (result case Ok(:final value)) await value.close();
        expect(result, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
        expect(await pendingMarker().readAsString(), foreign);
        expect(await publishedMarker().readAsString(), published);
        expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
        expect(File('${directory.path}/pilot.sqlite').existsSync(), isFalse);
      },
    );

    test(
      'a string version keeps an otherwise complete temporary marker refused',
      () async {
        final content = jsonEncode({
          'version': '4',
          'protocol': 'split-v1',
          'sourceSchemaVersion': 16,
          'state': 'importing',
          'initialFresh': true,
          'sourceEstablished': false,
          'origins': {'pilot': 'fresh', 'later': 'fresh'},
          'admittedOwners': <String>[],
        });
        await tearPending(content);
        final result = await fixtureCutover(directory).prepare();
        if (result case Ok(:final value)) await value.close();
        expect(result, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
        expect(await pendingMarker().readAsString(), content);
        expect(publishedMarker().existsSync(), isFalse);
        expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
        expect(File('${directory.path}/pilot.sqlite').existsSync(), isFalse);
      },
    );

    test(
      'a published marker keeps authority over a decodable temporary marker',
      () async {
        await (await prepare()).close();
        final published = await publishedMarker().readAsString();
        // Decodable but semantically stale: the published marker keeps
        // authority, so this temporary file is never validated or promoted.
        final stale = jsonEncode({
          'version': 2,
          'protocol': 'split-v1',
          'sourceSchemaVersion': 16,
          'state': 'importing',
          'initialFresh': false,
          'sourceEstablished': true,
          'origins': {'stale': 'legacy'},
          'admittedOwners': <String>[],
        });
        await tearPending(stale);
        final resumed = await prepare();
        await resumed.close();
        expect(await publishedMarker().readAsString(), published);
        expect(await pendingMarker().readAsString(), stale);
      },
    );

    // Incomplete UTF-8 is not a format claim either: the published marker keeps
    // authority, and the bytes survive untouched.
    for (final (label, tail) in [
      ('a trailing single byte', [0xC3]),
      ('a truncated multibyte sequence', [0xE2, 0x82]),
    ]) {
      test('a published marker keeps authority over $label', () async {
        await (await prepare()).close();
        final published = await publishedMarker().readAsBytes();
        final pending = pendingMarker();
        await pending.parent.create(recursive: true);
        await pending.writeAsBytes([
          ...utf8.encode('{"version": 2, "protocol": "split-v1"'),
          0x2C,
          ...tail,
        ]);
        final torn = await pending.readAsBytes();
        final admitted = await fixtureCutover(directory).admit();
        if (admitted case Ok(:final value)) await value.close();
        expect(admitted, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
        expect(await pending.readAsBytes(), torn);
        expect(await publishedMarker().readAsBytes(), published);
      });
    }

    test(
      'a truncated string version still restarts the first publication',
      () async {
        await tearPending('{"version": "4", "protocol": "split-v1", "sourceS');
        final admitted = await prepare();
        await admitted.close();
        expect(publishedMarker().existsSync(), isTrue);
        expect(pendingMarker().existsSync(), isFalse);
      },
    );

    test(
      'a torn first publication keeps the established source and imports it',
      () async {
        final sourceFile = File('${directory.path}/legacy.sqlite');
        final source = FixtureDatabase(sourceFile, legacy: true);
        await source.customStatement(
          "INSERT INTO sample VALUES (7, 'legacy-payload')",
        );
        await source.close();
        await tearPending('');
        final admitted = await prepare();
        await admitted.close();
        final published = jsonDecode(
          await publishedMarker().readAsString(),
        ) as Map<String, dynamic>;
        expect(published['initialFresh'], isFalse);
        expect(published['sourceEstablished'], isTrue);
        expect(published['origins'], {'pilot': 'legacy', 'later': 'legacy'});
        final pilot = FixtureDatabase(File('${directory.path}/pilot.sqlite'));
        final rows = await pilot.customSelect('SELECT data FROM sample').get();
        expect(rows.map((row) => row.read<String>('data')), ['legacy-payload']);
        await pilot.close();
        expect(sourceFile.existsSync(), isTrue);
        final preserved = sqlite3.open(
          sourceFile.path,
          mode: OpenMode.readOnly,
        );
        try {
          expect(preserved.userVersion, 16);
          final source = preserved.select('SELECT id, data FROM sample');
          expect(source, hasLength(1));
          expect(source.single['data'], 'legacy-payload');
        } finally {
          preserved.close();
        }
      },
    );

    test('a complete unpublished marker still resumes', () async {
      final first = await prepare();
      await first.close();
      final published = await publishedMarker().readAsString();
      await publishedMarker().delete();
      await tearPending(published);
      final owner = FixtureDatabase(File('${directory.path}/pilot.sqlite'));
      final before = await owner
          .customSelect('SELECT id, data FROM sample ORDER BY id')
          .get();
      await owner.close();
      final resumed = await prepare();
      await resumed.close();
      expect(publishedMarker().existsSync(), isTrue);
      expect(pendingMarker().existsSync(), isFalse);
      final ownerAfter = FixtureDatabase(
        File('${directory.path}/pilot.sqlite'),
      );
      final after = await ownerAfter
          .customSelect('SELECT id, data FROM sample ORDER BY id')
          .get();
      await ownerAfter.close();
      expect(after.length, before.length);
      expect(after.map((row) => row.data), before.map((row) => row.data));
      expect(await publishedMarker().readAsString(), published);
    });

    test('a published marker keeps authority over a torn temporary', () async {
      final first = await prepare();
      await first.close();
      final published = await publishedMarker().readAsString();
      await tearPending('{"version": 2,');
      final resumed = await prepare();
      await resumed.close();
      expect(await publishedMarker().readAsString(), published);
    });

    test('owner state keeps a torn marker refused and untouched', () async {
      final state = File('${directory.path}/pilot.sqlite');
      await state.writeAsString('owner-state');
      await tearPending('');
      final result = await fixtureCutover(directory).prepare();
      expect(result, isA<Err>());
      expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
      expect(await state.readAsString(), 'owner-state');
      expect(await pendingMarker().readAsString(), isEmpty);
    });

    test(
      'a destination family keeps a torn marker refused and untouched',
      () async {
        final family = File('${directory.path}/databases/labels.sqlite');
        await family.parent.create(recursive: true);
        await family.writeAsString('destination');
        await tearPending('');
        final result = await fixtureCutover(
          directory,
          destinationFamilies: [family],
        ).prepare();
        expect(result, isA<Err>());
        expect(await family.readAsString(), 'destination');
        expect(await pendingMarker().readAsString(), isEmpty);
        expect(File('${directory.path}/legacy.sqlite').existsSync(), isFalse);
      },
    );
  });

  group('quarantined lease', () {
    Future<({File lock, void Function(bool) confirm})> quarantined() async {
      final lock = File('${directory.path}/coordination/lifecycle.lock');
      await lock.parent.create(recursive: true);
      final lease = await NativeFileGate(lock)
          .acquire(exclusive: true, timeout: Duration.zero);
      var unconfirmed = true;
      lease.track(() async {
        if (unconfirmed) throw const LifecycleException('injected_late_close');
      });
      await expectLater(lease.close(), throwsA(isA<LifecycleException>()));
      return (lock: lock, confirm: (value) => unconfirmed = value);
    }

    test('the next preparation retries a late close acknowledgement', () async {
      final lease = await quarantined();
      lease.confirm(false);
      final admitted = await prepare();
      await admitted.close();
    });

    test(
      'a close future held open does not stall a compatible preparation',
      () async {
        final first = await prepare();
        final held = Completer<void>();
        first.track(() => held.future);
        // close() quarantines the lease before it awaits the disposer, so the
        // next preparation retries a close that this test never lets return
        // until the bounded preparation has already answered.
        final closing = first.close();
        final result = await fixtureCutover(directory)
            .prepare(timeout: const Duration(milliseconds: 100))
            .timeout(
              const Duration(seconds: 2),
              onTimeout: () => fail('prepare waited on a held close future'),
            );
        held.complete();
        await closing;
        // A shared lease is compatible with the quarantined one: the bounded
        // retry leaves the lock held and the admission proceeds under its own.
        expect(result, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
        await (result as Ok<RuntimeAdmission, LegacyImportFailure>).value
            .close();
      },
    );

    test(
      'an unconfirmed handle keeps every other admission excluded',
      () async {
        final (:lock, :confirm) = await quarantined();
        await expectLater(
          NativeFileGate(lock)
              .acquire(exclusive: false, timeout: Duration.zero),
          throwsA(isA<LifecycleException>()),
        );
        expect(await fixtureCutover(directory).prepare(), isA<Err>());
        expect(
          await fixtureCutover(directory).admit(timeout: Duration.zero),
          isA<Err>(),
        );
        await expectLater(
          NativeFileGate(lock).acquire(exclusive: true, timeout: Duration.zero),
          throwsA(isA<LifecycleException>()),
        );
        confirm(false);
        await LifecycleAdmission.retryQuarantined();
        final released = await NativeFileGate(lock)
            .acquire(exclusive: true, timeout: Duration.zero);
        await released.close();
      },
    );
  });
}

class _InspectionOwner extends FixtureOwner {
  final Result<OwnerReadiness, LegacyImportFailure> result;
  _InspectionOwner(Directory directory, this.result)
    : super('pilot', File('${directory.path}/pilot.sqlite'));

  @override
  Future<Result<OwnerReadiness, LegacyImportFailure>> inspect(
    LifecycleAdmission admission,
  ) async => result;
}
