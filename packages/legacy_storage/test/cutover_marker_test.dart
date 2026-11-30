import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart' show LegacyImportFailure;
import 'package:primitives/primitives.dart';

void main() {
  late Directory directory;
  late Directory coordination;
  late NativeFileGate gate;
  late ExclusiveAdmission admission;

  File marker() => File('${coordination.path}/split-v1.json');
  File temporary() => File('${marker().path}.tmp');

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cutover-marker-');
    coordination = Directory('${directory.path}/coordination');
    gate = NativeFileGate(File('${coordination.path}/lifecycle.lock'));
    admission = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
  });

  tearDown(() async {
    await admission.close();
    await LifecycleAdmission.retryQuarantined();
    await directory.delete(recursive: true);
  });

  Map<String, Object> markerJson({
    int version = 2,
    String protocol = 'split-v1',
    int sourceSchemaVersion = 16,
    bool initialFresh = false,
    bool sourceEstablished = true,
    String state = 'importing',
    Map<String, String> origins = const {'labels': 'legacy'},
    List<String> admittedOwners = const [],
  }) => {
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

  Future<Result<CutoverMarkerSnapshot, CutoverMarkerFailure>> inspect() =>
      inspectCutoverMarker(coordination, admission: admission);

  Future<CutoverMarkerFailure> inspectFailure() async {
    final result = await inspect();
    expect(result, isA<Err<CutoverMarkerSnapshot, CutoverMarkerFailure>>());
    return (result as Err<CutoverMarkerSnapshot, CutoverMarkerFailure>).failure;
  }

  test('reads a published importing marker without touching it', () async {
    await marker().writeAsString(
      jsonEncode(
        markerJson(
          origins: {'labels': 'legacy', 'secrets': 'legacy'},
          admittedOwners: ['labels'],
        ),
      ),
    );
    final before = await marker().readAsBytes();

    final result = await inspect();

    expect(result, isA<Ok<CutoverMarkerSnapshot, CutoverMarkerFailure>>());
    final snapshot =
        (result as Ok<CutoverMarkerSnapshot, CutoverMarkerFailure>).value;
    expect(snapshot.sourceSchemaVersion, 16);
    expect(snapshot.initialFresh, isFalse);
    expect(snapshot.sourceEstablished, isTrue);
    expect(snapshot.origins, {
      'labels': OwnerOrigin.legacy,
      'secrets': OwnerOrigin.legacy,
    });
    expect(snapshot.admittedOwners, {'labels'});
    expect(await marker().readAsBytes(), before);
    expect(temporary().existsSync(), isFalse);
  });

  test('a missing marker is missing, never an empty state', () async {
    expect(await inspectFailure(), isA<CutoverMarkerMissing>());
  });

  test('a never-created coordination directory is missing', () async {
    await admission.close();
    final absent = Directory('${directory.path}/absent');
    admission = await NativeFileGate(
      File('${absent.path}/lifecycle.lock'),
    ).acquire(exclusive: true, timeout: Duration.zero) as ExclusiveAdmission;
    absent.deleteSync(recursive: true);
    expect(
      await inspectCutoverMarker(absent, admission: admission),
      isA<Err<CutoverMarkerSnapshot, CutoverMarkerFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<CutoverMarkerMissing>(),
      ),
    );
  });

  test('a quarantined marker fails closed', () async {
    await marker().writeAsString(jsonEncode(markerJson()));
    File('${coordination.path}/split-v1.json.unreadable-1')
        .writeAsStringSync('{not json');
    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());
  });

  test('a temporary marker fails closed and is left untouched', () async {
    final torn = utf8.encode('{"version": 2, "protocol": "split-v1"');
    await temporary().writeAsBytes(torn);
    await marker().writeAsString(jsonEncode(markerJson()));
    final published = await marker().readAsBytes();

    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());

    expect(await temporary().readAsBytes(), torn);
    expect(await marker().readAsBytes(), published);
  });

  test(
    'a temporary marker alone is not recovered into a publication',
    () async {
      final torn = utf8.encode('{"version": 2');
      await temporary().writeAsBytes(torn);

      expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());

      expect(marker().existsSync(), isFalse);
      expect(await temporary().readAsBytes(), torn);
    },
  );

  test('malformed markers are unreadable', () async {
    await marker().writeAsString('{not json');
    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());

    await marker().writeAsBytes([0xff, 0xfe, 0x00]);
    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());
  });

  test('a future or foreign format is unsupported', () async {
    await marker().writeAsString(jsonEncode(markerJson(version: 4)));
    expect(await inspectFailure(), isA<CutoverMarkerUnsupported>());

    await marker().writeAsString(jsonEncode(markerJson(protocol: 'split-v2')));
    expect(await inspectFailure(), isA<CutoverMarkerUnsupported>());
  });

  test('retiring and retired markers are not importing', () async {
    for (final state in [RetirementState.retiring, RetirementState.retired]) {
      await marker().writeAsString(
        jsonEncode(markerJson(version: 3, state: state.name)),
      );
      expect(await inspectFailure(), isA<CutoverMarkerNotImporting>());
    }
  });

  test('contradictory provenance is unreadable', () async {
    await marker().writeAsString(
      jsonEncode(markerJson(sourceEstablished: false)),
    );
    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());

    await marker().writeAsString(
      jsonEncode(markerJson(origins: {'labels': 'fresh'})),
    );
    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());

    await marker().writeAsString(
      jsonEncode(
        markerJson(sourceEstablished: false, admittedOwners: ['labels']),
      ),
    );
    expect(await inspectFailure(), isA<CutoverMarkerUnreadable>());
  });

  test('a closed lease is a programmer error', () async {
    await admission.close();
    await expectLater(inspect(), throwsArgumentError);
  });

  test('marker refusals stay in the single legacy import family', () {
    // Rule #11: one public sealed failure family per member. A marker refusal
    // is a nested closed family of LegacyImportFailure, not a second root.
    const refusals = <CutoverMarkerFailure>[
      CutoverMarkerMissing(),
      CutoverMarkerUnreadable(),
      CutoverMarkerUnsupported(),
      CutoverMarkerNotImporting(),
    ];
    for (final refusal in refusals) {
      expect(refusal, isA<LegacyImportFailure>());
      expect(refusal.logMessage, isNull);
    }
  });
}
