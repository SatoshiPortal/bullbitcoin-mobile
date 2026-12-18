import 'package:primitives/primitives.dart';
import 'package:swaps/order_swaps.dart';
import 'package:sync/sync.dart';

/// Recovers the fee of the exact payin saved with a resumable order.
final class ReadPreparedTransferFeeUsecase {
  const ReadPreparedTransferFeeUsecase();

  Future<int?> execute(OrderSwapRecord record) async {
    final payin = record.signedPayinTransaction;
    if (payin == null) return null;
    return switch ((record.inNetwork, record.payinIsPsbt)) {
      (OrderSwapNetwork.bitcoin, true) => switch (bitcoinPsbtFee(payin)) {
        Ok(value: final fee) when fee >= 0 => fee,
        _ => null,
      },
      (OrderSwapNetwork.liquid, false) => switch (await liquidPsetFees(payin)) {
        Ok(value: final effect) when effect.feeSat >= 0 => effect.feeSat,
        _ => null,
      },
      _ => null,
    };
  }
}
