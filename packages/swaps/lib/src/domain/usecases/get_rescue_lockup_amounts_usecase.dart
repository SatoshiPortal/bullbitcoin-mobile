import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/entities/restored_swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/swap_resolver.dart';

class GetRescueLockupAmountsUsecase {
  final SwapResolver _resolver;

  const GetRescueLockupAmountsUsecase(this._resolver);

  Future<Result<RescueLockupAmounts, SwapsFailure>> execute(
    RestoredSwap restored,
  ) => _resolver.rescueLockupAmounts(restored);
}
