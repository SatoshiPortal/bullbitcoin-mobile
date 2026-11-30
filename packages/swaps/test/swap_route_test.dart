import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

void main() {
  group('SwapRoute.resolve', () {
    test('is Boltz only until the user turns the fallback on', () {
      expect(
        SwapRoute.resolve(
          exchangeFallbackEnabled: false,
          devModeEnabled: false,
          override: SwapRouteOverride.auto,
        ),
        SwapRoute.boltz,
      );
      expect(
        SwapRoute.resolve(
          exchangeFallbackEnabled: true,
          devModeEnabled: false,
          override: SwapRouteOverride.auto,
        ),
        SwapRoute.boltzWithExchangeFallback,
      );
    });

    test('ignores the override outside dev mode', () {
      expect(
        SwapRoute.resolve(
          exchangeFallbackEnabled: false,
          devModeEnabled: false,
          override: SwapRouteOverride.exchangeOnly,
        ),
        SwapRoute.boltz,
      );
    });

    test('pins the provider in dev mode', () {
      expect(
        SwapRoute.resolve(
          exchangeFallbackEnabled: true,
          devModeEnabled: true,
          override: SwapRouteOverride.boltzOnly,
        ),
        SwapRoute.boltz,
      );
      expect(
        SwapRoute.resolve(
          exchangeFallbackEnabled: false,
          devModeEnabled: true,
          override: SwapRouteOverride.exchangeOnly,
        ),
        SwapRoute.exchange,
      );
      expect(
        SwapRoute.resolve(
          exchangeFallbackEnabled: true,
          devModeEnabled: true,
          override: SwapRouteOverride.auto,
        ),
        SwapRoute.boltzWithExchangeFallback,
      );
    });
  });

  group('SwapRoute.fallsBackToExchangeAfter', () {
    const unavailable = SwapsBoltzUnavailableFailure();
    const creationUnconfirmed = SwapsBoltzCreationUnconfirmedFailure();
    const outOfLimits = SwapsAmountOutOfLimitsFailure(minSat: 1, maxSat: 2);
    const rejected = SwapsBoltzRejectedFailure();
    const network = SwapsNetworkFailure();

    test('falls back only when the creation request to Boltz failed', () {
      const route = SwapRoute.boltzWithExchangeFallback;
      expect(route.fallsBackToExchangeAfter(unavailable), isTrue);
      expect(route.fallsBackToExchangeAfter(outOfLimits), isFalse);
      expect(route.fallsBackToExchangeAfter(creationUnconfirmed), isFalse);
      expect(route.fallsBackToExchangeAfter(rejected), isFalse);
      expect(route.fallsBackToExchangeAfter(network), isFalse);
    });

    test('never falls back without the user opt-in', () {
      expect(SwapRoute.boltz.fallsBackToExchangeAfter(unavailable), isFalse);
      expect(SwapRoute.boltz.fallsBackToExchangeAfter(outOfLimits), isFalse);
    });
  });
}
