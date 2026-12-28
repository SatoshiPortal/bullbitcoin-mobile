import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

void main() {
  group('SwapRoute.resolve', () {
    test('uses the provider the user chose', () {
      expect(
        SwapRoute.resolve(override: SwapRouteOverride.boltz),
        SwapRoute.boltz,
      );
      expect(
        SwapRoute.resolve(override: SwapRouteOverride.exchange),
        SwapRoute.exchange,
      );
    });

    test('no route combines both providers', () {
      expect(SwapRoute.values, [SwapRoute.boltz, SwapRoute.exchange]);
      expect(SwapRoute.boltz.startsWithBoltz, isTrue);
      expect(SwapRoute.exchange.startsWithBoltz, isFalse);
    });
  });

  group('SwapRouteOverride.fromStored', () {
    test('nothing stored is Boltz', () {
      expect(SwapRouteOverride.fromStored(null), SwapRouteOverride.boltz);
    });

    test('reads the current names', () {
      expect(SwapRouteOverride.fromStored('boltz'), SwapRouteOverride.boltz);
      expect(
        SwapRouteOverride.fromStored('exchange'),
        SwapRouteOverride.exchange,
      );
    });

    test('still reads the names stored before the choice was the user\'s', () {
      expect(SwapRouteOverride.fromStored('auto'), SwapRouteOverride.boltz);
      expect(
        SwapRouteOverride.fromStored('boltzOnly'),
        SwapRouteOverride.boltz,
      );
      expect(
        SwapRouteOverride.fromStored('exchangeOnly'),
        SwapRouteOverride.exchange,
      );
    });

    test('an unknown name is Boltz', () {
      expect(SwapRouteOverride.fromStored('nope'), SwapRouteOverride.boltz);
    });
  });
}
