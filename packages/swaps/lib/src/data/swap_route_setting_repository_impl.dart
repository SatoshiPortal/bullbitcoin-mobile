import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/entities/swap_failure.dart';
import '../domain/entities/swap_route.dart';
import '../domain/repositories/swap_route_setting_repository.dart';

class SwapRouteSettingRepositoryImpl implements SwapRouteSettingRepository {
  static const _routeOverrideKey = 'swaps.route_override';

  @override
  Future<Result<SwapRouteOverride, SwapsFailure>> getRouteOverride() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_routeOverrideKey);
      return Ok(SwapRouteOverride.fromStored(stored));
    } catch (e, st) {
      log.warning(
        'Failed to read the swap route override: ${e.runtimeType}',
        trace: st,
      );
      return const Err(SwapsStorageFailure());
    }
  }

  @override
  Future<Result<void, SwapsFailure>> setRouteOverride(
    SwapRouteOverride override,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_routeOverrideKey, override.name)) {
        return const Err(
          SwapsStorageFailure('Failed to persist the swap route override'),
        );
      }
      return const Ok(null);
    } catch (e, st) {
      log.warning(
        'Failed to persist the swap route override: ${e.runtimeType}',
        trace: st,
      );
      return const Err(SwapsStorageFailure());
    }
  }
}
