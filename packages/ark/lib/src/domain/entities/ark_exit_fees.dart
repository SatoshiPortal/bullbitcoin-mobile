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

  /// The part of [due] that replaces a payment already made, which
  /// [remaining] leaves out.
  final Sats raises;

  /// The fees the user accepted for these exits.
  final Sats accepted;

  /// Already paid for these exits, without the payments [due] replaces.
  final Sats paid;

  ArkExitFees({
    required List<ArkExitFee> due,
    required this.remaining,
    Sats? raises,
    Sats? accepted,
    Sats? paid,
  }) : due = List.unmodifiable(due),
       raises = raises ?? Sats.zero,
       accepted = accepted ?? Sats.zero,
       paid = paid ?? Sats.zero;

  static final none = ArkExitFees(due: const [], remaining: Sats.zero);

  /// What these exits cost in all: [paid] and what is still to pay.
  Sats get total {
    final now = due.fold(
      BigInt.zero,
      (sum, fee) => sum + (fee.feeByCoins.firstOrNull?.value ?? BigInt.zero),
    );
    final toPay = remaining.value + raises.value;
    return Sats(paid.value + (now > toPay ? now : toPay));
  }
}
