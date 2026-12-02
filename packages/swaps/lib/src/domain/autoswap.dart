import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../log.dart';
import 'entities/auto_swap.dart';
import 'entities/swap_failure.dart';
import 'entities/swap_route.dart';

typedef ReadAutoSwapSettings =
    Future<Result<AutoSwap, AutoswapFailure>> Function(LiquidNetwork network);
typedef _RunProvider = Future<Result<String, AutoswapFailure>> Function(
  AutoSwap settings, {
  required LiquidNetwork network,
});

/// Decides whether to start an automatic swap and which provider may run it.
///
/// The host supplies wallet and payment operations and serializes execution
/// (the foreground watcher permits one run at a time).
/// Only [AutoswapBoltzUnavailableFailure] from the Boltz callback permits
/// fallback, and it must mean the creation request itself failed with no
/// answer or a 5xx. An amount out of bounds, an unconfirmed creation or an
/// exception never permits fallback.
abstract interface class Autoswap {
  static Autoswap open({
    required ReadAutoSwapSettings readSettings,
    required Future<SwapRoute> Function() resolveRoute,
    required Future<Result<String, AutoswapFailure>> Function(
      AutoSwap settings, {
      required LiquidNetwork network,
    })
    runBoltz,
    required Future<Result<String, AutoswapFailure>> Function(
      AutoSwap settings, {
      required LiquidNetwork network,
    })
    runExchange,
  }) => _Autoswap(readSettings, resolveRoute, runBoltz, runExchange);

  /// Runs for [network], the Liquid network whose wallet just synced. Settings
  /// of another network are never read, and an autoswap never moves funds on
  /// a wallet that is not on [network].
  @useResult
  Future<Result<String, AutoswapFailure>> execute({
    required LiquidNetwork network,
  });
}

final class _Autoswap implements Autoswap {
  final ReadAutoSwapSettings _readSettings;
  final Future<SwapRoute> Function() _resolveRoute;
  final _RunProvider _runBoltz;
  final _RunProvider _runExchange;

  const _Autoswap(
    this._readSettings,
    this._resolveRoute,
    this._runBoltz,
    this._runExchange,
  );

  @override
  @useResult
  Future<Result<String, AutoswapFailure>> execute({
    required LiquidNetwork network,
  }) async {
    try {
      return await _execute(network);
    } on Exception catch (error) {
      // A thrown provider exception does not establish that no write happened.
      return Err(AutoswapExecutionFailure(error.runtimeType.toString()));
    }
  }

  Future<Result<String, AutoswapFailure>> _execute(
    LiquidNetwork network,
  ) async {
    final AutoSwap settings;
    switch (await _readSettings(network)) {
      case Ok(:final value):
        settings = value;
      case Err(:final failure):
        return Err(failure);
    }
    if (!settings.enabled || settings.showWarning) {
      return const Err(AutoswapDisabledFailure());
    }
    if (settings.violation case final violation?) {
      return Err(AutoswapInvalidSettingsFailure(violation));
    }
    final route = await _resolveRoute();
    if (!route.startsWithBoltz) {
      return _runExchange(settings, network: network);
    }
    final result = await _runBoltz(settings, network: network);
    if (result case Err(failure: AutoswapBoltzUnavailableFailure())
        when route == SwapRoute.boltzWithExchangeFallback) {
      swapsLog.fine(
        '[Autoswap] Boltz cannot take the transfer, using the exchange',
      );
      return _runExchange(settings, network: network);
    }
    return result;
  }
}
