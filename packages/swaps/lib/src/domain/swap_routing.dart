import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'entities/swap_failure.dart';
import 'entities/swap_route.dart';
import 'repositories/swap_route_setting_repository.dart';

/// Reads and changes the swap provider choice without exposing its storage.
abstract interface class SwapRouting {
  /// Resolves the operating route, using Boltz when the choice is unreadable.
  Future<SwapRoute> resolveRoute();

  /// Reads the stored choice for editing, without masking storage failures.
  @useResult
  Future<Result<SwapRouteSettings, SwapsFailure>> readRouteSettings();

  @useResult
  Future<Result<void, SwapsFailure>> setRouteOverride(
    SwapRouteOverride override,
  );
}

final class StoredSwapRouting implements SwapRouting {
  final SwapRouteSettingRepository _repository;

  const StoredSwapRouting(this._repository);

  @override
  Future<SwapRoute> resolveRoute() async => SwapRoute.resolve(
    override: (await _repository.getRouteOverride()).fold(
      (value) => value,
      (_) => SwapRouteOverride.boltz,
    ),
  );

  @override
  Future<Result<SwapRouteSettings, SwapsFailure>> readRouteSettings() async =>
      switch (await _repository.getRouteOverride()) {
        Ok(:final value) => Ok((override: value)),
        Err(:final failure) => Err(failure),
      };

  @override
  Future<Result<void, SwapsFailure>> setRouteOverride(
    SwapRouteOverride override,
  ) => _repository.setRouteOverride(override);
}
