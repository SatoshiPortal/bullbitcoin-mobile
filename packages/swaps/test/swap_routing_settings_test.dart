import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart';
import 'package:swaps/src/domain/repositories/swap_route_setting_repository.dart';
import 'package:swaps/src/domain/swap_routing.dart';
import 'package:test/test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSwapRouteSettingRepository extends Mock
    implements SwapRouteSettingRepository {}

void main() {
  late _MockSwapRouteSettingRepository routeSettings;
  late SwapRouting routing;

  setUp(() {
    routeSettings = _MockSwapRouteSettingRepository();
    when(() => routeSettings.getRouteOverride())
        .thenAnswer((_) async => const Ok(SwapRouteOverride.exchange));
    routing = StoredSwapRouting(routeSettings);
  });

  test('returns the stored provider choice', () async {
    final result = await routing.readRouteSettings();

    expect(
      switch (result) {
        Ok(:final value) => value,
        Err() => null,
      },
      (override: SwapRouteOverride.exchange),
    );
  });

  test('an unreadable setting is a failure, not a default', () async {
    when(() => routeSettings.getRouteOverride())
        .thenAnswer((_) async => const Err(SwapsStorageFailure()));

    expect(
      await routing.readRouteSettings(),
      isA<Err<SwapRouteSettings, SwapsFailure>>(),
    );
  });

  test('stores the provider the user picks', () async {
    when(() => routeSettings.setRouteOverride(SwapRouteOverride.exchange))
        .thenAnswer((_) async => const Ok(null));

    final result = await routing.setRouteOverride(SwapRouteOverride.exchange);

    expect(result, isA<Ok<void, SwapsFailure>>());
    verify(() => routeSettings.setRouteOverride(SwapRouteOverride.exchange))
        .called(1);
  });
}
