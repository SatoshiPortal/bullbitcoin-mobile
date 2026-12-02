import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_presence.dart';
import 'package:legacy_rescue/src/legacy_rescue_feature.dart';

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

  Future<Widget?> admit({
    required LegacyRescueInspect inspect,
    bool isAndroid = true,
  }) => LegacyRescueFeature.admitWith(
    onContactSupport: (_, {String? message}) {},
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
        ),
        isNull,
      );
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
    },
  );

  for (final (label, presence)
      in <(String, Result<LegacyRescuePresence, LegacyRescueFailure>)>[
        ('a legacy candidate', const Ok(LegacyRescuePresence.legacyCandidate)),
        ('a blocked store', const Ok(LegacyRescuePresence.blocked)),
        (
          'a failed inspection',
          const Err(
            LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable),
          ),
        ),
      ]) {
    test('$label fails closed into the rescue', () async {
      expect(await admit(inspect: inspectionOf(presence)), isNotNull);
    });
  }

  test('an inspection that throws fails closed into the rescue', () async {
    expect(
      await admit(
        inspect: () async => throw Exception('inspection unavailable'),
      ),
      isNotNull,
    );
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
