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

  void stubRoute({required Result<SwapRouteOverride, SwapsFailure> override}) {
    when(() => routeSettings.getRouteOverride())
        .thenAnswer((_) async => override);
  }

  setUp(() {
    routeSettings = _MockSwapRouteSettingRepository();
    routing = StoredSwapRouting(routeSettings);
  });

  test('routes to Boltz when the user chose Boltz', () async {
    stubRoute(override: const Ok(SwapRouteOverride.boltz));

    expect(await routing.resolveRoute(), SwapRoute.boltz);
  });

  test('routes to the exchange when the user chose it', () async {
    stubRoute(override: const Ok(SwapRouteOverride.exchange));

    expect(await routing.resolveRoute(), SwapRoute.exchange);
  });

  test('an unreadable choice keeps swaps on Boltz', () async {
    stubRoute(override: const Err(SwapsStorageFailure()));

    expect(await routing.resolveRoute(), SwapRoute.boltz);
  });
}
