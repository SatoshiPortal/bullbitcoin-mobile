import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/entities/swap_route.dart';
import 'package:swaps/src/util.dart';
import 'package:test/test.dart';

BoltzApiException _noAnswer() =>
    BoltzApiException(kind: 'HTTP', message: 'Failed to send request');

BoltzApiException _answered(int status) => BoltzApiException(
  kind: 'HTTPStatusNotSuccess',
  message: 'HTTP Status Not Success: $status, {"error":"quote moved"}',
);

/// Boltz creates the swap inside the request it answers: it re-checks the
/// quote and records the swap before answering. Only a refusal it sent back
/// proves that nothing exists, so which phase a failure belongs to decides
/// what the caller may do with it.
void main() {
  const route = SwapRoute.boltzWithExchangeFallback;

  SwapsFailure failureOf(Object error) => classifySwapCreationFailure(error);

  Object preflightCause(Object classified) => switch (classified) {
    SwapCreationPreflightException(:final cause) => cause,
    _ => fail('expected a preflight creation failure, got $classified'),
  };

  group('before the request', () {
    test('is preflight and keeps the cause of the failure', () {
      final attempt = SwapCreationAttempt();
      final error = _noAnswer();

      final classified = attempt.classify(error);

      expect(preflightCause(classified), same(error));
    });

    test('keeps the availability meaning the fallback depends on', () {
      final classified = SwapCreationAttempt().classify(_noAnswer());

      final failure = failureOf(preflightCause(classified));

      expect(failure, isA<SwapsBoltzUnavailableFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isTrue);
    });

    test('keeps a refusal-shaped cause refused', () {
      final classified = SwapCreationAttempt().classify(_answered(400));

      final failure = failureOf(preflightCause(classified));

      expect(failure, isA<SwapsBoltzRejectedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });
  });

  group('during the request', () {
    test('a refusal Boltz answered is raised unchanged', () async {
      final attempt = SwapCreationAttempt();
      final refusal = _answered(400);

      await expectLater(
        attempt.send(() async => throw refusal),
        throwsA(same(refusal)),
      );

      expect(attempt.classify(refusal), same(refusal));
      final failure = failureOf(refusal);
      expect(failure, isA<SwapsBoltzRejectedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });

    for (final status in [500, 502, 418]) {
      test('an answer with status $status is unconfirmed', () async {
        final attempt = SwapCreationAttempt();
        final error = _answered(status);

        await expectLater(
          attempt.send(() async => throw error),
          throwsA(same(error)),
        );

        final failure = failureOf(attempt.classify(error));

        expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
        expect(route.fallsBackToExchangeAfter(failure), isFalse);
      });
    }

    test('no answer at all is unconfirmed', () async {
      final attempt = SwapCreationAttempt();
      final error = _noAnswer();

      await expectLater(
        attempt.send(() async => throw error),
        throwsA(same(error)),
      );

      final failure = failureOf(attempt.classify(error));

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });
  });

  group('once the request returned', () {
    test('a 4xx from the quote re-check is unconfirmed', () async {
      final attempt = SwapCreationAttempt();
      expect(await attempt.send(() async => 'created swap'), 'created swap');

      final failure = failureOf(attempt.classify(_answered(400)));

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });

    test('a quote mismatch is unconfirmed', () async {
      final attempt = SwapCreationAttempt();
      await attempt.send(() async => 'created swap');

      final failure = failureOf(
        attempt.classify(
          SwapsException('Boltz lockup amount does not match the quoted fees'),
        ),
      );

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });

    test('a local persistence failure is unconfirmed', () async {
      final attempt = SwapCreationAttempt();
      await attempt.send(() async => 'created swap');

      final failure = failureOf(
        attempt.classify(Exception('no secure-storage blob for 7xKq')),
      );

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });

    test('a later no-answer is unconfirmed too', () async {
      final attempt = SwapCreationAttempt();
      await attempt.send(() async => 'created swap');

      final failure = failureOf(attempt.classify(_noAnswer()));

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
      expect(route.fallsBackToExchangeAfter(failure), isFalse);
    });
  });

  group('refusal predicate', () {
    test('a definitive answer is a refusal, a missing one is not', () {
      expect(isSwapCreationRefusal(_answered(400)), isTrue);
      expect(isSwapCreationRefusal(_noAnswer()), isFalse);
      expect(isSwapCreationRefusal(_answered(503)), isFalse);
      expect(isSwapCreationRefusal(_answered(418)), isFalse);
      expect(
        isSwapCreationRefusal(
          const SwapsAmountOutOfLimitsException(minSat: 1000, maxSat: 1000000),
        ),
        isTrue,
      );
      expect(isSwapCreationRefusal(SwapsException('other')), isFalse);
    });
  });
}
