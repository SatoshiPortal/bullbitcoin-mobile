import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_presence.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';

/// The background-safe probe: classification only, and nothing else.
void main() {
  FakeLegacyRescueTransport transport() => FakeLegacyRescueTransport();

  void inspection(
    FakeLegacyRescueTransport fake, {
    required LegacyStoreFormat format,
    bool sourcePresent = true,
    bool priorStoreHint = false,
  }) {
    fake.inspection = LegacyInspection(
      format: format,
      sourcePresent: sourcePresent,
      priorStoreHint: priorStoreHint,
    );
  }

  LegacyRescuePresence presenceOf(
    Result<LegacyRescuePresence, LegacyRescueFailure> result,
  ) => result.fold(
    (presence) => presence,
    (failure) => fail('unexpected failure ${failure.runtimeType}'),
  );

  LegacyRescueFailure failureOf(
    Result<LegacyRescuePresence, LegacyRescueFailure> result,
  ) => result.fold((_) => fail('unexpected presence'), (failure) => failure);

  test(
    'a fresh install and a current store are normal, not a rescue',
    () async {
      final fake = transport()
        ..inspection = const LegacyInspection(
          format: LegacyStoreFormat.empty,
          sourcePresent: false,
          priorStoreHint: false,
        );
      expect(
        presenceOf(await LegacyRescueProbe.inspectWith(fake)),
        LegacyRescuePresence.normal,
      );

      inspection(fake, format: LegacyStoreFormat.gcm);
      expect(
        presenceOf(await LegacyRescueProbe.inspectWith(fake)),
        LegacyRescuePresence.normal,
      );
    },
  );

  test('both historical stores are a legacy candidate', () async {
    final fake = transport();
    for (final format in [LegacyStoreFormat.esp, LegacyStoreFormat.cbc]) {
      inspection(fake, format: format);
      expect(
        presenceOf(await LegacyRescueProbe.inspectWith(fake)),
        LegacyRescuePresence.legacyCandidate,
        reason: format.name,
      );
    }
  });

  test('surviving data without a readable store is blocked', () async {
    final fake = transport()
      ..inspection = const LegacyInspection(
        format: LegacyStoreFormat.empty,
        sourcePresent: false,
        priorStoreHint: true,
      );
    expect(
      presenceOf(await LegacyRescueProbe.inspectWith(fake)),
      LegacyRescuePresence.blocked,
    );
  });

  test(
    'a store holding a historical layout beside another is a candidate',
    () async {
      final fake = transport();
      inspection(fake, format: LegacyStoreFormat.mixed);
      expect(
        presenceOf(await LegacyRescueProbe.inspectWith(fake)),
        LegacyRescuePresence.legacyCandidate,
      );
      expect(fake.calls, ['inspect']);
    },
  );

  test('a failed inspection is a failure, never "normal"', () async {
    final fake = transport()..inspectFailureCode = 'unavailable';
    expect(
      failureOf(await LegacyRescueProbe.inspectWith(fake)),
      isA<LegacyRescueUnavailableFailure>(),
    );

    // The probe is retryable: the next inspection answers.
    fake.inspectFailureCode = null;
    inspection(fake, format: LegacyStoreFormat.cbc);
    expect(
      presenceOf(await LegacyRescueProbe.inspectWith(fake)),
      LegacyRescuePresence.legacyCandidate,
    );
  });

  test('nothing but inspect is called: no PIN and no budget', () async {
    final fake = transport();
    inspection(fake, format: LegacyStoreFormat.esp);

    await LegacyRescueProbe.inspectWith(fake);
    await LegacyRescueProbe.inspectWith(fake);

    // This is what makes the probe safe in a WorkManager engine: preparing
    // adopts the attempt budget, revealing compares the PIN and starts one.
    // Neither is reached, and no PIN is ever submitted.
    expect(fake.calls, ['inspect', 'inspect']);
    expect(fake.pins, isEmpty);
    expect(fake.seeds, isEmpty);
  });

  test('a probe never reveals the rescue it classified', () async {
    final fake = transport();
    inspection(fake, format: LegacyStoreFormat.esp);
    fake.seeds = {'seed_73c5da0a': '{"runtimeType":"mnemonic"}'};

    final presence = presenceOf(await LegacyRescueProbe.inspectWith(fake));
    expect(presence, LegacyRescuePresence.legacyCandidate);

    // The foreground still has to open and submit the PIN on its own.
    final admission = await openLegacyRescueForTest(fake);
    expect(switch (admission) {
      Ok(:final value) => value,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    }, isA<LegacyStoreReadable>());
    expect(fake.calls, ['inspect', 'inspect', 'prepare']);

    // Opening prepared the store; it did not compare a PIN or read a value.
    expect(fake.pins, isEmpty);
  });

  group('the foreground admission', () {
    const fresh = LegacyInspection(
      format: LegacyStoreFormat.empty,
      sourcePresent: false,
      priorStoreHint: false,
    );

    test('an untouched device is claimed for the current plugin', () async {
      final fake = transport()..inspection = fresh;
      final claim = FakeLegacyStoreClaim();

      expect(
        presenceOf(await admitLegacyStore(transport: fake, claim: claim)),
        LegacyRescuePresence.normal,
      );
      expect(fake.calls, ['inspect', 'unclaimed']);
      expect(claim.records, 1);
    });

    test('a device the native check calls touched is not claimed', () async {
      final fake = transport()
        ..inspection = fresh
        ..untouched = false;
      final claim = FakeLegacyStoreClaim();

      expect(
        presenceOf(await admitLegacyStore(transport: fake, claim: claim)),
        LegacyRescuePresence.normal,
      );
      expect(fake.calls, ['inspect', 'unclaimed']);
      expect(claim.records, 0);
    });

    test('a check that fails writes nothing and starts normally', () async {
      final fake = transport()
        ..inspection = fresh
        ..unclaimedFailureCode = 'unreadable';
      final claim = FakeLegacyStoreClaim();

      expect(
        presenceOf(await admitLegacyStore(transport: fake, claim: claim)),
        LegacyRescuePresence.normal,
      );
      expect(claim.records, 0);
    });

    test('a record that cannot be written still starts normally', () async {
      final fake = transport()..inspection = fresh;
      final claim = FakeLegacyStoreClaim()
        ..failure = const FormatException('preferences unavailable');

      expect(
        presenceOf(await admitLegacyStore(transport: fake, claim: claim)),
        LegacyRescuePresence.normal,
      );
      expect(claim.records, 0);
    });

    for (final (label, inspection, presence)
        in <(String, LegacyInspection, LegacyRescuePresence)>[
          (
            'a current store',
            const LegacyInspection(
              format: LegacyStoreFormat.gcm,
              sourcePresent: true,
              priorStoreHint: false,
            ),
            LegacyRescuePresence.normal,
          ),
          (
            'a legacy store',
            const LegacyInspection(
              format: LegacyStoreFormat.cbc,
              sourcePresent: true,
              priorStoreHint: false,
            ),
            LegacyRescuePresence.legacyCandidate,
          ),
          (
            'a mixed store',
            const LegacyInspection(
              format: LegacyStoreFormat.mixed,
              sourcePresent: true,
              priorStoreHint: false,
            ),
            LegacyRescuePresence.legacyCandidate,
          ),
          (
            'a missing store',
            const LegacyInspection(
              format: LegacyStoreFormat.empty,
              sourcePresent: false,
              priorStoreHint: true,
            ),
            LegacyRescuePresence.blocked,
          ),
        ]) {
      test('$label is never claimed', () async {
        final fake = transport()..inspection = inspection;
        final claim = FakeLegacyStoreClaim();

        expect(
          presenceOf(await admitLegacyStore(transport: fake, claim: claim)),
          presence,
        );
        expect(fake.calls, ['inspect']);
        expect(claim.records, 0);
      });
    }

    test('a failed inspection claims nothing', () async {
      final fake = transport()..inspectFailureCode = 'unreadable';
      final claim = FakeLegacyStoreClaim();

      expect(
        failureOf(await admitLegacyStore(transport: fake, claim: claim)),
        isA<LegacyStoreUnavailableFailure>(),
      );
      expect(fake.calls, ['inspect']);
      expect(claim.records, 0);
    });

    test('the background probe never claims', () async {
      final fake = transport()..inspection = fresh;

      await LegacyRescueProbe.inspectWith(fake);
      expect(
        await defersBackgroundStorage(
          inspect: () => LegacyRescueProbe.inspectWith(fake),
          isAndroid: true,
        ),
        isFalse,
      );
      expect(fake.calls, ['inspect', 'inspect']);
    });
  });

  group('the background deferral policy', () {
    test('a normal store lets the headless engine continue', () async {
      final fake = transport();
      inspection(fake, format: LegacyStoreFormat.gcm);

      expect(
        await defersBackgroundStorage(
          inspect: () => LegacyRescueProbe.inspectWith(fake),
          isAndroid: true,
        ),
        isFalse,
      );
      expect(fake.calls, ['inspect']);
    });

    for (final (label, inspection) in <(String, LegacyInspection)>[
      (
        'a legacy candidate',
        const LegacyInspection(
          format: LegacyStoreFormat.esp,
          sourcePresent: true,
          priorStoreHint: true,
        ),
      ),
      (
        'a blocked store',
        const LegacyInspection(
          format: LegacyStoreFormat.empty,
          sourcePresent: false,
          priorStoreHint: true,
        ),
      ),
    ]) {
      test('$label defers the headless engine', () async {
        final fake = transport()..inspection = inspection;

        expect(
          await defersBackgroundStorage(
            inspect: () => LegacyRescueProbe.inspectWith(fake),
            isAndroid: true,
          ),
          isTrue,
        );
      });
    }

    test('a failed inspection defers instead of continuing', () async {
      final fake = transport()..inspectFailureCode = 'unreadable';

      expect(
        await defersBackgroundStorage(
          inspect: () => LegacyRescueProbe.inspectWith(fake),
          isAndroid: true,
        ),
        isTrue,
      );
    });

    test('a non-Android platform never inspects the store', () async {
      var inspections = 0;

      expect(
        await defersBackgroundStorage(
          inspect: () async {
            inspections++;
            throw StateError('the probe must not run off Android');
          },
          isAndroid: false,
        ),
        isFalse,
      );
      expect(inspections, 0);
    });
  });
}
