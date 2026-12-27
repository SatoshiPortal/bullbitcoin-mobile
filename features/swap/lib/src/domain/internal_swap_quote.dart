import 'package:swaps/swaps.dart';

/// Source principal, wallet debit, and destination credit are distinct legs.
final class InternalSwapQuote {
  final int? sourcePrincipal;
  final int? destinationCredit;
  final int? lockupFee;
  final int? claimFee;
  final int? refundFee;
  final int? serverFee;
  final int? serviceFee;

  /// The provider's rate behind [serviceFee], in percent units.
  final double? serviceFeePercent;

  InternalSwapQuote(ChainSwap swap, {int? preparedLockupFee, int? orderCredit})
    : sourcePrincipal = swap.paymentAmount,
      lockupFee = preparedLockupFee ?? swap.fees?.lockupFee,
      destinationCredit = switch (orderCredit ?? swap.receieveAmount) {
        final credit? when credit >= 0 => credit,
        _ => null,
      },
      claimFee = swap.fees?.refundFee == null ? swap.fees?.claimFee : null,
      refundFee = swap.fees?.refundFee,
      serverFee = swap.fees?.serverNetworkFees,
      serviceFee = switch (swap.fees) {
        final fees? when fees.boltzPercent != null => fees.boltzFeeFromPercent(
          swap.paymentAmount,
        ),
        final fees? => fees.boltzFee,
        null => null,
      },
      serviceFeePercent = swap.fees?.boltzPercent;

  const InternalSwapQuote.sameChain({int? principal, this.lockupFee})
    : sourcePrincipal = principal,
      destinationCredit = principal,
      claimFee = null,
      refundFee = null,
      serverFee = null,
      serviceFee = null,
      serviceFeePercent = null;

  int? get sourceDebit => switch ((sourcePrincipal, lockupFee)) {
    (final principal?, final fee?) => principal + fee,
    _ => null,
  };

  int? get totalFee => switch ((sourceDebit, destinationCredit)) {
    (final debit?, final credit?) => debit - credit,
    _ => null,
  };

  /// Difference between the price actually quoted and the itemized schedule.
  int? get adjustment => switch (totalFee) {
    final total? =>
      total -
          [
            lockupFee,
            claimFee,
            refundFee,
            serverFee,
            serviceFee,
          ].nonNulls.fold<int>(0, (sum, fee) => sum + fee),
    null => null,
  };
}
