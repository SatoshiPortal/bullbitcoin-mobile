import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/src/data/data.dart';
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/testing.dart';

/// The repository's own refusals: the parts of the read that must hold even
/// when the native side answers, and the failures that are typed here.
void main() {
  test('a read with no prepared inventory never reaches the store', () async {
    final transport = FakeLegacyRescueTransport();
    final repository = LegacyRescueRepository(transport);
    final authority = SessionAuthority();
    final token = authority.grant('legacy rescue');

    for (final count in [0, -1]) {
      final result = await repository.readSeeds(
        'grant-00000000000000000000000000000000',
        SessionScope(authority, token),
        count,
      );

      final failure = result.fold(
        (value) => fail('an empty inventory must not read as ${value.length}'),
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

    // Nothing crossed the channel: an ambiguous count is refused up front.
    expect(transport.calls, isEmpty);
  });
}
