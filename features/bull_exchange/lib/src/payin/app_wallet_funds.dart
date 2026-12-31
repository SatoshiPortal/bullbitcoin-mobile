import 'package:meta/meta.dart';

/// What an app wallet holds for an order, read when Continue is pressed.
@immutable
sealed class AppWalletFunds {
  const AppWalletFunds();
}

/// The wallet, its coins or the fee rate could not be read: nothing is
/// known about what it can pay.
final class AppWalletUnreadable extends AppWalletFunds {
  const AppWalletUnreadable();

  @override
  bool operator ==(Object other) => other is AppWalletUnreadable;

  @override
  int get hashCode => (AppWalletUnreadable).hashCode;
}

/// The wallet was read: [balanceSats] is its unfrozen coins, [maxSats]
/// those less the Max fee reserve (`appWalletMaxSat`), null when the reserve
/// takes everything or the fee rate can't be read.
final class AppWalletBalance extends AppWalletFunds {
  final int balanceSats;
  final int? maxSats;

  const AppWalletBalance({required this.balanceSats, required this.maxSats});

  /// The whole balance or more can't be paid: no fee is left, on chain or
  /// on Liquid (whose fee is paid in L-BTC too). An amount between Max and
  /// the balance may still fit with fewer inputs or a slower fee: the payin
  /// finds out with the fee picked on the review.
  bool canPay(int sats) => sats < balanceSats;

  @override
  bool operator ==(Object other) =>
      other is AppWalletBalance &&
      other.balanceSats == balanceSats &&
      other.maxSats == maxSats;

  @override
  int get hashCode => Object.hash(AppWalletBalance, balanceSats, maxSats);
}
