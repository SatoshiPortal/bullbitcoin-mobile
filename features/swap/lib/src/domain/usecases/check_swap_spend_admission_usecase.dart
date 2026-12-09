import 'package:primitives/primitives.dart';
import 'package:swaps/order_swaps.dart';
import 'package:sync/sync.dart';
import 'package:sync/write.dart';

class CheckSwapSpendAdmissionUsecase {
  final WalletNativeRuntime _sync;

  const CheckSwapSpendAdmissionUsecase(this._sync);

  Future<Result<void, SwapFailure>> execute(WalletKey wallet) async =>
      switch (await _sync.checkSpendAdmission(wallet)) {
        Ok() => const Ok(null),
        Err(failure: SyncBusyFailure()) => const Err(
          SwapSpendBlockedFailure(busy: true),
        ),
        Err() => const Err(SwapSpendBlockedFailure(busy: false)),
      };
}
