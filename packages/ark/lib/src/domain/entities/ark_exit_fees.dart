import 'package:primitives/primitives.dart';

/// An exit transaction that waits for a fee. It confirms only with a child
/// that spends its [anchor] and pays for both, broadcast together with it.
final class ArkExitFee {
  final String exitTxid;
  final Outpoint anchor;
  final Sats anchorAmount;

  /// What the child must pay when it spends 1, 2, 3… native SegWit coins.
  final List<Sats> feeByCoins;

  ArkExitFee({
    required this.exitTxid,
    required this.anchor,
    required this.anchorAmount,
    required List<Sats> feeByCoins,
  }) : feeByCoins = List.unmodifiable(feeByCoins);
}

/// What the emergency exits under way need paid on-chain.
final class ArkExitFees {
  /// Payable now.
  final List<ArkExitFee> due;

  /// Estimated for every transaction still to broadcast.
  final Sats remaining;

  /// Estimated for every payment still to make: [remaining], and the raises
  /// of payments already made.
  final Sats outstanding;

  /// The fees the user accepted for these exits.
  final Sats accepted;

  /// Already paid for these exits, without the payments [due] replaces.
  final Sats paid;

  ArkExitFees({
    required List<ArkExitFee> due,
    required this.remaining,
    Sats? outstanding,
    Sats? accepted,
    Sats? paid,
  }) : due = List.unmodifiable(due),
       outstanding = outstanding ?? remaining,
       accepted = accepted ?? Sats.zero,
       paid = paid ?? Sats.zero;

  static final none = ArkExitFees(due: const [], remaining: Sats.zero);

  /// What these exits cost in all: [paid] and what is still to pay.
  Sats get total {
    final now = due.fold(
      BigInt.zero,
      (sum, fee) => sum + (fee.feeByCoins.firstOrNull?.value ?? BigInt.zero),
    );
    final later = outstanding.value;
    return Sats(paid.value + (now > later ? now : later));
  }
}
