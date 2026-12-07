import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';

/// Watches the swap behind a transaction.
///
/// Emits a `Result` per event rather than throwing, so a watcher failure is a
/// value the cubit can switch on like any other. [WatchSwapUsecase] already
/// models every recoverable watch failure, so this only maps the engine's
/// failure family onto the transaction one; no raw reason crosses the boundary.
class WatchTransactionSwapUsecase {
  final WatchSwapUsecase _watchSwapUsecase;

  const WatchTransactionSwapUsecase(this._watchSwapUsecase);

  Stream<Result<Swap, TransactionFailure>> execute(String swapId) =>
      _watchSwapUsecase
          .execute(swapId)
          .map(
            (result) => switch (result) {
              Ok(:final value) => Ok<Swap, TransactionFailure>(value),
              Err(:final failure) => Err<Swap, TransactionFailure>(
                TransactionSwapUnavailableFailure(
                  'watchSwap failed: ${failure.runtimeType}',
                ),
              ),
            },
          );
}
