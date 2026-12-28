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

  /// Estimated for every transaction still to broadcast, [due] included.
  final Sats remaining;

  ArkExitFees({required List<ArkExitFee> due, required this.remaining})
    : due = List.unmodifiable(due);

  static final none = ArkExitFees(due: const [], remaining: Sats.zero);
}
