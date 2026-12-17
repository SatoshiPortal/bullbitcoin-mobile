import 'package:primitives/primitives.dart' show LiquidNetwork;

import 'entities/auto_swap.dart';

/// Settings for one Liquid network's automatic swap.
abstract interface class AutoSwapSettingsRepository {
  Future<AutoSwap> getAutoSwapParams(LiquidNetwork network);

  Future<void> updateAutoSwapParams(
    LiquidNetwork network,
    AutoSwap params, {
    bool Function()? canCommit,
  });
}
