import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_reader.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';

/// The repository's own refusals: the parts of the reveal that must hold even
/// when the native side answers, and the failures that are typed here.
void main() {
  test('a reveal with no prepared inventory never reaches the store', () async {
    final transport = FakeLegacyRescueTransport();
    final repository = LegacyRescueReader(transport);

    for (final count in [0, -1]) {
      final result = await repository.reveal(
        '1234',
        expectedCount: count,
        scope: LegacySeedScope(),
      );

      final failure = result.fold(
        (value) => fail('an empty inventory must not reveal ${value.length}'),
        (failure) => failure,
      );
      expect(
        failure,
        isA<LegacyStoreUnavailableFailure>().having(
          (f) => f.problem,
          'problem',
          LegacyStoreProblem.inconsistent,
        ),
        reason: 'expected count $count',
      );
    }

    // Nothing crossed the channel: an ambiguous count is refused up front, and
    // no guess was spent on it.
    expect(transport.calls, isEmpty);
  });
}
