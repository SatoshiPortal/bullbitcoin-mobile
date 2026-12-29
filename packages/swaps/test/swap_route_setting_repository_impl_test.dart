import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/swap_route_setting_repository_impl.dart';
import 'package:swaps/swaps.dart' show SwapRouteOverride, SwapsFailure;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SwapRouteSettingRepositoryImpl repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = SwapRouteSettingRepositoryImpl();
  });

  test('the swap provider defaults to Boltz and persists', () async {
    final before = await repository.getRouteOverride();
    expect(
      (before as Ok<SwapRouteOverride, SwapsFailure>).value,
      SwapRouteOverride.boltz,
    );

    final saved = await repository.setRouteOverride(SwapRouteOverride.exchange);
    final after = await repository.getRouteOverride();

    expect(saved, isA<Ok<void, SwapsFailure>>());
    expect(
      (after as Ok<SwapRouteOverride, SwapsFailure>).value,
      SwapRouteOverride.exchange,
    );
  });

  for (final (stored, expected) in [
    ('auto', SwapRouteOverride.boltz),
    ('boltzOnly', SwapRouteOverride.boltz),
    ('exchangeOnly', SwapRouteOverride.exchange),
  ]) {
    test('the legacy stored name $stored reads as ${expected.name}', () async {
      SharedPreferences.setMockInitialValues({'swaps.route_override': stored});

      final result = await repository.getRouteOverride();

      expect((result as Ok<SwapRouteOverride, SwapsFailure>).value, expected);
    });
  }

  test(
    'a stored exchange fallback opt-in no longer changes the provider',
    () async {
      SharedPreferences.setMockInitialValues({
        'swaps.exchange_fallback.enabled': true,
      });

      final result = await repository.getRouteOverride();

      expect(
        (result as Ok<SwapRouteOverride, SwapsFailure>).value,
        SwapRouteOverride.boltz,
      );
    },
  );

  test('an unknown stored override reads as Boltz', () async {
    SharedPreferences.setMockInitialValues({'swaps.route_override': 'nope'});

    final result = await repository.getRouteOverride();

    expect(
      (result as Ok<SwapRouteOverride, SwapsFailure>).value,
      SwapRouteOverride.boltz,
    );
  });
}
