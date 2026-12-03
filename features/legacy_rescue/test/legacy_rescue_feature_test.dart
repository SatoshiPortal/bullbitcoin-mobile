import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_presence.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/legacy_rescue_feature.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';
import 'package:legacy_rescue/src/ui/screens/legacy_rescue_screen.dart';

/// The pre-startup admission: only a store this build classified as normal may
/// reach the ordinary startup, and nothing ambiguous is ever read as fresh.
void main() {
  LegacyRescueInspect inspectionOf(
    Result<LegacyRescuePresence, LegacyRescueFailure> result, {
    void Function()? onCall,
  }) => () async {
    onCall?.call();
    return result;
  };

  final presented = <Widget>[];

  setUp(presented.clear);

  test(
    'without a scripted inspection the admission claims the device',
    () async {
      final transport = FakeLegacyRescueTransport()
        ..inspection = const LegacyInspection(
          format: LegacyStoreFormat.empty,
          sourcePresent: false,
          priorStoreHint: false,
        );
      final claim = FakeLegacyStoreClaim();

      expect(
        await LegacyRescueFeature.admitWith(
          onContactSupport: (_, {String? message}) {},
          present: presented.add,
          transport: transport,
          claim: claim,
          isAndroid: true,
        ),
        isNull,
      );
      expect(transport.calls, ['inspect', 'unclaimed']);
      expect(claim.records, 1);
      expect(presented, isEmpty);
    },
  );

  Future<Widget?> admit({
    required LegacyRescueInspect inspect,
    bool isAndroid = true,
  }) => LegacyRescueFeature.admitWith(
    onContactSupport: (_, {String? message}) {},
    present: presented.add,
    inspect: inspect,
    isAndroid: isAndroid,
  );

  test(
    'production admit takes only composition inputs and never probes here',
    () async {
      // A host test is not Android, so production admit returns without asking
      // the native inspection: the platform is the only seam it owns.
      expect(
        await LegacyRescueFeature.admit(
          onContactSupport: (_, {String? message}) {},
          present: presented.add,
        ),
        isNull,
      );
      expect(presented, isEmpty);
    },
  );

  test(
    'a fresh install or a current store continues the ordinary startup',
    () async {
      expect(
        await admit(
          inspect: inspectionOf(const Ok(LegacyRescuePresence.normal)),
        ),
        isNull,
        reason: 'the ordinary startup owns a normal store',
      );
      expect(presented, isEmpty);
    },
  );

  for (final (label, presence)
      in <(String, Result<LegacyRescuePresence, LegacyRescueFailure>)>[
        ('a legacy candidate', const Ok(LegacyRescuePresence.legacyCandidate)),
        ('a blocked store', const Ok(LegacyRescuePresence.blocked)),
      ]) {
    test('$label mounts the rescue', () async {
      expect(await admit(inspect: inspectionOf(presence)), isNotNull);
      expect(presented, isEmpty);
    });
  }

  /// Answers each inspection from [answers] in turn, tapping the retry of the
  /// screen the admission presented in between.
  Future<Widget?> admitThrough(
    List<Future<Result<LegacyRescuePresence, LegacyRescueFailure>> Function()>
    answers,
  ) async {
    var inspections = 0;
    final admission = admit(inspect: () => answers[inspections++]());
    for (var attempt = 1; attempt < answers.length; attempt++) {
      await pumpEventQueue();
      expect(presented, hasLength(attempt), reason: 'one screen per failure');
      (presented.last as LegacyRescueRetryScreen).onRetry();
    }
    final screen = await admission;
    expect(inspections, answers.length);
    return screen;
  }

  Future<Result<LegacyRescuePresence, LegacyRescueFailure>> failed() async =>
      const Err(LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable));

  test('a failed inspection decides nothing: it waits for a retry and never '
      'reaches the ordinary startup or the rescue on its own', () async {
    var settled = false;
    final admission = admit(inspect: failed).whenComplete(() => settled = true);
    await pumpEventQueue();

    expect(presented.single, isA<LegacyRescueRetryScreen>());
    expect(settled, isFalse);
    // Nothing else resolves it; the test ends with the admission pending.
    unawaited(admission);
  });

  test(
    'a store this build owns starts normally once a retry reads it',
    () async {
      final screen = await admitThrough([
        failed,
        () async => throw Exception('inspection unavailable'),
        () async => const Ok(LegacyRescuePresence.normal),
      ]);

      expect(screen, isNull);
      expect(presented, hasLength(2));
    },
  );

  test('a legacy store is rescued once a retry reads it', () async {
    final screen = await admitThrough([
      failed,
      () async => const Ok(LegacyRescuePresence.legacyCandidate),
    ]);

    expect(screen, isNotNull);
    expect(screen, isNot(isA<LegacyRescueRetryScreen>()));
  });

  test('a non-Android platform never probes the previous store', () async {
    var inspections = 0;

    final screen = await admit(
      inspect: () async {
        inspections++;
        throw StateError('the native inspection must not run');
      },
      isAndroid: false,
    );

    expect(screen, isNull);
    expect(inspections, 0);
  });
}
