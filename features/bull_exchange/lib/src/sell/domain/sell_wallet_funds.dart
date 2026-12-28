import 'package:meta/meta.dart';

/// What an app wallet holds for a sale, read when Continue is pressed.
@immutable
sealed class SellWalletFunds {
  const SellWalletFunds();
}

/// The wallet, its coins or the fee rate could not be read: nothing is
/// known about what it can pay.
final class SellWalletUnreadable extends SellWalletFunds {
  const SellWalletUnreadable();

  @override
  bool operator ==(Object other) => other is SellWalletUnreadable;

  @override
  int get hashCode => (SellWalletUnreadable).hashCode;
}

/// The wallet was read: [balanceSats] is its unfrozen coins, [maxSats]
/// those less the Max fee reserve (`sellMaxSat`), null when the reserve
/// takes everything or the fee rate can't be read.
final class SellWalletBalance extends SellWalletFunds {
  final int balanceSats;
  final int? maxSats;

  const SellWalletBalance({required this.balanceSats, required this.maxSats});

  /// The whole balance or more can't be paid: no fee is left, on chain or
  /// on Liquid (whose fee is paid in L-BTC too). An amount between Max and
  /// the balance may still fit with fewer inputs or a slower fee: the payin
  /// finds out with the fee picked on the review.
  bool canPay(int sats) => sats < balanceSats;

  @override
  bool operator ==(Object other) =>
      other is SellWalletBalance &&
      other.balanceSats == balanceSats &&
      other.maxSats == maxSats;

  @override
  int get hashCode => Object.hash(SellWalletBalance, balanceSats, maxSats);
}
