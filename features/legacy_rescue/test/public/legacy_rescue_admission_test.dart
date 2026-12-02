import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';

/// The admission is a classification, not a failure: only an unambiguous
/// historical store reaches a PIN gate, and nothing ambiguous is ever "empty".
void main() {
  Future<LegacyStoreAdmission> admit(
    FakeLegacyRescueTransport transport,
  ) async {
    final result = await openLegacyRescueForTest(transport);
    return switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    };
  }

  LegacyRescueFailure failureOf(
    Result<LegacyStoreAdmission, LegacyRescueFailure> result,
  ) => result.fold(
    (value) => fail('unexpected admission ${value.runtimeType}'),
    (failure) => failure,
  );

  test('a fresh install is not a rescue', () async {
    final transport = FakeLegacyRescueTransport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.empty,
        sourcePresent: false,
        priorStoreHint: false,
      );

    final admission = await admit(transport);

    expect(
      admission,
      isA<LegacyStoreNotApplicable>().having(
        (a) => a.reason,
        'reason',
        LegacyStoreNotApplicableReason.freshInstall,
      ),
    );
    expect(transport.calls, ['inspect']);
  });

  test('an empty store beside older files is missing, not fresh', () async {
    final transport = FakeLegacyRescueTransport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.empty,
        sourcePresent: false,
        priorStoreHint: true,
      );

    final admission = await admit(transport);

    expect(
      admission,
      isA<LegacyStoreBlocked>().having(
        (a) => a.reason,
        'reason',
        LegacyStoreBlockedReason.storeMissing,
      ),
    );
  });

  test('the current store belongs to the normal upgrade path', () async {
    final transport = FakeLegacyRescueTransport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.gcm,
        sourcePresent: true,
        priorStoreHint: true,
      );

    final admission = await admit(transport);

    expect(
      admission,
      isA<LegacyStoreNotApplicable>().having(
        (a) => a.reason,
        'reason',
        LegacyStoreNotApplicableReason.modernStore,
      ),
    );
    expect(transport.calls, ['inspect']);
  });

  for (final format in [LegacyStoreFormat.mixed, LegacyStoreFormat.unknown]) {
    test(
      '$format is ambiguous and asks for support, never for a reset',
      () async {
        final transport = FakeLegacyRescueTransport()
          ..inspection = LegacyInspection(
            format: format,
            sourcePresent: true,
            priorStoreHint: true,
          );

        final admission = await admit(transport);

        expect(
          admission,
          isA<LegacyStoreBlocked>().having(
            (a) => a.reason,
            'reason',
            LegacyStoreBlockedReason.storeAmbiguous,
          ),
        );
        expect(transport.calls, ['inspect']);
      },
    );
  }

  for (final format in [LegacyStoreFormat.esp]) {
    test('$format is admitted with its PIN state and seed count', () async {
      final transport = FakeLegacyRescueTransport()
        ..inspection = LegacyInspection(
          format: format,
          sourcePresent: true,
          priorStoreHint: true,
        )
        ..preparation = LegacyPreparation(
          format: format,
          pinRequired: true,
          seedCount: 3,
          retryAfter: const Duration(seconds: 30),
          preparation: 1,
        );

      final admission = await admit(transport);

      final ready = admission as LegacyStoreReadable;
      expect(ready.rescue.state.pinRequired, isTrue);
      expect(ready.rescue.state.seedCount, 3);
      expect(ready.rescue.state.retryAfter, const Duration(seconds: 30));
      expect(transport.calls, ['inspect', 'prepare']);
    });
  }

  test('a legacy store with no seed is inconsistent, never ready', () async {
    final transport = FakeLegacyRescueTransport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.esp,
        pinRequired: true,
        seedCount: 0,
        retryAfter: Duration.zero,
        preparation: 1,
      );

    final result = await openLegacyRescueForTest(transport);

    // An empty inventory is ambiguous: it must not admit a rescue whose PIN
    // gate leads to a successful read of nothing.
    expect(
      failureOf(result),
      isA<LegacyStoreUnavailableFailure>().having(
        (f) => f.problem,
        'problem',
        LegacyStoreProblem.inconsistent,
      ),
    );
    expect(transport.calls, ['inspect', 'prepare']);
  });

  test('a historical CBC store is classified, then refused as support-only', () async {
    // This build classifies the old layout but decodes no seed from it: the
    // screen must be able to say so, and the refusal is a support state rather
    // than a fresh install or an empty store.
    final transport = FakeLegacyRescueTransport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.cbc,
        sourcePresent: true,
        priorStoreHint: true,
      )
      ..prepareFailureCode = 'unsupported';

    final result = await openLegacyRescueForTest(transport);

    expect(
      failureOf(result),
      isA<LegacyStoreUnavailableFailure>().having(
        (f) => f.problem,
        'problem',
        LegacyStoreProblem.unsupported,
      ),
    );
    expect(transport.calls, ['inspect', 'prepare']);
  });

  test('a failed inspection is retryable and never a classification', () async {
    final transport = FakeLegacyRescueTransport()
      ..inspectFailureCode = 'changed';

    final first = await openLegacyRescueForTest(transport);
    expect(
      failureOf(first),
      isA<LegacyStoreUnavailableFailure>().having(
        (f) => f.problem,
        'problem',
        LegacyStoreProblem.changed,
      ),
    );

    // The retry starts from scratch and can classify.
    transport
      ..inspectFailureCode = null
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.empty,
        sourcePresent: false,
        priorStoreHint: false,
      );
    expect(await admit(transport), isA<LegacyStoreNotApplicable>());
  });

  test('every native read problem keeps its own cause', () async {
    const expected = {
      'locked': LegacyStoreProblem.locked,
      'unreadable': LegacyStoreProblem.unreadable,
      'changed': LegacyStoreProblem.changed,
      'inconsistent': LegacyStoreProblem.inconsistent,
      'unsupported': LegacyStoreProblem.unsupported,
    };
    for (final entry in expected.entries) {
      final transport = FakeLegacyRescueTransport()
        ..inspectFailureCode = entry.key;

      final result = await openLegacyRescueForTest(transport);

      final value = failureOf(result);
      expect(
        value,
        isA<LegacyStoreUnavailableFailure>().having(
          (f) => f.problem,
          'problem',
          entry.value,
        ),
        reason: 'code ${entry.key}',
      );
      // No foreign text travels: only the fixed log message.
      expect(value.logMessage, 'legacy store unavailable');
    }
  });

  test('a missing native plugin is unavailable, not empty', () async {
    final transport = FakeLegacyRescueTransport()
      ..inspectFailureCode = 'unavailable';

    final result = await openLegacyRescueForTest(transport);

    expect(failureOf(result), isA<LegacyRescueUnavailableFailure>());
  });

  test(
    'an unrecognized native code becomes a fixed cause, never its text',
    () async {
      final transport = FakeLegacyRescueTransport()
        ..inspectFailureCode = 'IllegalStateException: /data/user/0/secret';

      final result = await openLegacyRescueForTest(transport);

      final failure = failureOf(result);
      expect(
        failure,
        isA<LegacyStoreUnavailableFailure>().having(
          (f) => f.problem,
          'problem',
          LegacyStoreProblem.unreadable,
        ),
      );
      expect(failure.logMessage, isNot(contains('IllegalStateException')));
      expect(failure.logMessage, isNot(contains('/data')));
    },
  );

  test('a failed preparation is a failure, not an admission', () async {
    final transport = FakeLegacyRescueTransport()
      ..prepareFailureCode = 'inconsistent';

    final result = await openLegacyRescueForTest(transport);

    expect(
      failureOf(result),
      isA<LegacyStoreUnavailableFailure>().having(
        (f) => f.problem,
        'problem',
        LegacyStoreProblem.inconsistent,
      ),
    );
  });

  test('without the Android plugin the rescue reports unavailable', () async {
    // Host tests are not Android: this exercises the real transport, not a
    // fake, so the non-Android classification is covered by the production
    // path.
    final result = await LegacyRescue.open();

    expect(failureOf(result), isA<LegacyRescueUnavailableFailure>());
  });
}
