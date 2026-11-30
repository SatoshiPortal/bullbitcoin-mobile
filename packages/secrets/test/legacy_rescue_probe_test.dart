import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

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

    for (final format in [LegacyStoreFormat.mixed, LegacyStoreFormat.unknown]) {
      inspection(fake, format: format);
      expect(
        presenceOf(await LegacyRescueProbe.inspectWith(fake)),
        LegacyRescuePresence.blocked,
        reason: format.name,
      );
    }
  });

  test('a failed inspection is a failure, never "normal"', () async {
    final fake = transport()
      ..inspectFailure = const LegacyRescueException('unavailable');
    expect(
      failureOf(await LegacyRescueProbe.inspectWith(fake)),
      isA<LegacyRescueUnavailableFailure>(),
    );

    // The probe is retryable: the next inspection answers.
    fake.inspectFailure = null;
    inspection(fake, format: LegacyStoreFormat.cbc);
    expect(
      presenceOf(await LegacyRescueProbe.inspectWith(fake)),
      LegacyRescuePresence.legacyCandidate,
    );
  });

  test('nothing but inspect is called: no PIN, no budget, no grant', () async {
    final fake = transport();
    inspection(fake, format: LegacyStoreFormat.esp);

    await LegacyRescueProbe.inspectWith(fake);
    await LegacyRescueProbe.inspectWith(fake);

    // This is what makes the probe safe in a WorkManager engine: prepare
    // decrypts the PIN state, authorize compares it and starts the attempt
    // budget, readSeeds needs a grant, and lock revokes one. None is reached.
    expect(fake.calls, ['inspect', 'inspect']);
    expect(fake.pins, isEmpty);
    expect(fake.grants, isEmpty);
  });

  test('a probe never authorizes the rescue it classified', () async {
    final fake = transport();
    inspection(fake, format: LegacyStoreFormat.cbc);

    final presence = presenceOf(await LegacyRescueProbe.inspectWith(fake));
    expect(presence, LegacyRescuePresence.legacyCandidate);

    // The foreground still has to open and authorize on its own.
    final admission = await openLegacyRescueForTest(fake);
    final rescue = switch (admission) {
      Ok(:final value) => (value as LegacyRescueReady).rescue,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    };
    expect(fake.calls, ['inspect', 'inspect', 'prepare']);
    expect(
      (await rescue.read()).fold(
        (value) => fail('a read must not be authorized'),
        (failure) => failure,
      ),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
  });
}
