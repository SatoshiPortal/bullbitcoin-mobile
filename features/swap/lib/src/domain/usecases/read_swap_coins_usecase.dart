import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

class ReadSwapCoinsUsecase {
  final Sync _sync;

  const ReadSwapCoinsUsecase(this._sync);

  Future<Result<CoinList, SyncFailure>> execute(WalletKey wallet) async =>
      switch (await _sync.loadWallet(wallet)) {
        Ok(:final value) when value.key != wallet => const Err(
          SyncInvalidCatalogFailure(),
        ),
        Ok(:final value) => switch (value.snapshot?.coins?.spendable) {
          final coins? => Ok(coins),
          null => const Err(SyncBusyFailure()),
        },
        Err(:final failure) => Err(failure),
      };
}
