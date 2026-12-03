import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_reader.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';

final class _DecodeFailureTransport implements LegacyRescueTransport {
  final Error Function() failure;

  const _DecodeFailureTransport(this.failure);

  Never _throw() => throw failure();

  @override
  Future<LegacyInspection> inspect() async => _throw();

  @override
  Future<bool> unclaimed() async => _throw();

  @override
  Future<LegacyPreparation> prepare() async => _throw();

  @override
  Future<LegacyRevealReply> reveal(String pin, int preparation) async =>
      _throw();

  @override
  Future<void> lock(int preparation) async => _throw();
}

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
        (value) =>
            fail('an empty inventory must not reveal ${value.seeds.length}'),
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

  test(
    'reader programming errors are not relabelled as codec failures',
    () async {
      for (final error in <Error>[
        RangeError('reader indexing bug'),
        TypeError(),
      ]) {
        final reader = LegacyRescueReader(_DecodeFailureTransport(() => error));
        await expectLater(reader.inspect(), throwsA(same(error)));
      }
    },
  );

  test('a reader without a preparation never invokes reveal or lock', () async {
    final transport = FakeLegacyRescueTransport();
    final reader = LegacyRescueReader(transport);

    final revealed = await reader.reveal(
      '1234',
      expectedCount: 1,
      scope: LegacySeedScope(),
    );
    expect(
      revealed.fold((_) => null, (failure) => failure),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(
      (await reader.lock()).fold((_) => null, (failure) => failure),
      isA<LegacyRescueNotAuthorizedFailure>(),
    );
    expect(transport.calls, isEmpty);
  });
}
