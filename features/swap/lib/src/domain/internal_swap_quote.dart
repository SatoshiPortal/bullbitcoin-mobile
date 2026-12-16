import 'package:swaps/swaps.dart';

/// The prepared lockup spends its output amount plus the source network fee.
/// The destination quote already accounts for the fees taken from the swap.
final class InternalSwapQuote {
  final int sourceDebit;
  final int? destinationCredit;
  final int? lockupFee;
  final int? claimFee;
  final int? refundFee;
  final int? serverFee;
  final int? serviceFee;
  final int? totalFee;

  InternalSwapQuote(ChainSwap swap, {int? preparedLockupFee})
    : this._(swap, swap.fees, swap.fees?.lockupFee ?? preparedLockupFee);

  InternalSwapQuote._(ChainSwap swap, SwapFees? fees, this.lockupFee)
    : sourceDebit = swap.paymentAmount + (lockupFee ?? 0),
      destinationCredit = switch (swap.receieveAmount) {
        final credit? when credit >= 0 => credit,
        _ => null,
      },
      claimFee = fees?.refundFee == null ? fees?.claimFee : null,
      refundFee = fees?.refundFee,
      serverFee = fees?.serverNetworkFees,
      serviceFee = fees?.boltzPercent == null
          ? fees?.boltzFee
          : fees?.boltzFeeFromPercent(swap.paymentAmount),
      totalFee = fees == null && lockupFee == null
          ? null
          : (fees?.totalFeesMinusLockup(swap.paymentAmount) ?? 0) +
                (lockupFee ?? 0);
}
